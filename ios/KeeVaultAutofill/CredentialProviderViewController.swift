import AuthenticationServices
import DomainParser
import Foundation
import LocalAuthentication
import KdbxSwift
import Logging
import Puppy

var initialised = false
var logFormat = LogFormatter()
var oslog: OSLogger?
var puppy: Puppy?

class CredentialProviderViewController: ASCredentialProviderViewController {
    
    var embeddedNavigationController: UINavigationController {
        return children.first as! UINavigationController
    }
    
    var mainController: KeeVaultViewController {
        return embeddedNavigationController.viewControllers.first as! KeeVaultViewController
    }
    
    var sharedGroupName: String?
    var userId: String?
    var sharedDefaults: UserDefaults?
    var domainParser = try! DomainParser()
    var key: ByteArray?
    var keyStatus: OSStatus?
    let iOSBugWorkaroundAuthenticationDelay = 0.25
    
    override func present(_ viewControllerToPresent: UIViewController,
                            animated flag: Bool,
                            completion: (() -> Void)? = nil) {
        viewControllerToPresent.modalPresentationStyle = .fullScreen
        super.present(viewControllerToPresent, animated: flag, completion: completion)
      }

    override func viewDidLoad() {
        
        // This appears to be the earliest point in the autofill lifecycle and it may be
        // called on a re-used or newly instantiated instance of this view controller (although allegedly the documentation about it being potentially reused is wrong since iOS version 3)
        if (!initialised) {
            oslog = OSLogger("com.keevault.keevault.oslog", logFormat: logFormat)
            puppy = Puppy()
            LoggingSystem.bootstrap {
                var handler = MyPuppyLogHandler(label: $0, puppy: puppy!)
                handler.logLevel = .trace
                return handler
            }
            initialised = true
        }
        
        mainController.selectionDelegate = self
        mainController.domainParser = self.domainParser
        sharedGroupName = Bundle.main.infoDictionary!["KeeVaultSharedDefaultGroupName"] as? String
        sharedDefaults = UserDefaults(suiteName: sharedGroupName)
        mainController.sharedDefaults = sharedDefaults
        
        //TODO:f: maybe observe user change in case that helps with sign-out / registration workflow?
        //sharedDefaults?.addObserver(<#T##observer: NSObject##NSObject#>, forKeyPath: <#T##String#>, context: <#T##UnsafeMutableRawPointer?#>)
        //  UserDefaults.standard.addObserver(self, forKeyPath: "myKey", options: NSKeyValueObservingOptions.new, context: nil)
        
        userId = getUserIdFromSharedSettings()
        let debugEnabled = getDebugEnabledFromSharedSettings()
        
        // May be some more efficient way of inspecting current loggers?
        puppy?.removeAll()
        puppy!.add(oslog!)
        var fileOutputEnabled = false
        if (debugEnabled) {
            let documentsDirectory = FileManager().containerURL(forSecurityApplicationGroupIdentifier: sharedGroupName!)
            let fileURL = documentsDirectory!.appendingPathComponent("logs/autofill-log.txt").absoluteURL
            let rotationConfig = RotationConfig(suffixExtension: .numbering,
                                                maxFileSize: 3 * 1024 * 1024,
                                                maxArchivedFilesCount: 10)
            do {
                let fileRotation = try FileRotationLogger("com.keevault.keevault.filerotation",
                                        logFormat: logFormat,
                                        fileURL: fileURL,
                                          rotationConfig: rotationConfig)
                puppy!.add(fileRotation)
                fileOutputEnabled = true
            } catch {
                print("Failed to enable file logging")
            }
        }
        Logger.reloadConfig()
        Logger.appLog.info("Logger started", metadata: ["public:debugEnabled": "\(debugEnabled)", "public:fileOutputEnabled": "\(fileOutputEnabled)", "userId": "\(userId ?? "not set")"])
    }
    
    /*
     Prepare your UI to list available credentials for the user to choose from. The items in
     'serviceIdentifiers' describe the service the user is logging in to, so your extension can
     prioritize the most relevant credentials in the list.
     */
    override func prepareCredentialList(for serviceIdentifiers: [ASCredentialServiceIdentifier]) {
        // iOS supplies a punycode URL for requests from Safari. App identifiers are probably hostnames
        // or domains and there is no documentation to say if they are punycode, so we assume they are
        // until real world experience suggests otherwise. Not all apps have a service identifier!
        // Entries are matched on the whole identifier (scheme, host and path where the entry's match
        // method needs them), not just its domain.
        
        DispatchQueue.main.asyncAfter(deadline: .now() + iOSBugWorkaroundAuthenticationDelay) { [self] in
            (key, keyStatus) = getKeyForUser(userId: userId)
            if key == nil {
                Logger.appLog.error("User key not found or expired", metadata: ["public:keyStatus": "\(keyStatus ?? 0)", "userId": "\(userId ?? "not set")"])
                var message = "Your access key needs to be refreshed before you can AutoFill Kee Vault entries. Click OK and then sign in to the main Kee Vault app. You can then use AutoFill until your chosen expiry time is next reached."
                message += keyStatus != nil ? " Technical error code: \(String(describing: keyStatus))" : ""
                mainController.initWithAuthError(message: message)
                return
            }
            
            let requests = serviceIdentifiers.compactMap {
                KPRPCUrlRequest.make(
                    identifier: $0.identifier,
                    isUrl: $0.type == ASCredentialServiceIdentifier.IdentifierType.URL,
                    resolver: mainController.hostResolver)
            }
            Logger.appLog.debug("service identifiers parsed")
            let dbFileManager = DatabaseFileManager(status: Set<DatabaseFile.StatusFlag>(), preTransformedKeyMaterial: key!, userId: userId!, sharedGroupName: sharedGroupName!, sharedDefaults: sharedDefaults!)
            let dbFile = dbFileManager.loadFromFile()
            let db = dbFile.database
            var entries: [Entry] = []
            Logger.appLog.debug("preparing data for main VC")
            db.root?.collectAllEntries(to: &entries)
            entries = entries.filter({ !KPRPCEntryConfig.forEntry($0 as! Entry2).hide })
            mainController.requests = requests
            mainController.matchSettings = KPRPCDatabaseSettings.forDatabase(db).normalised(mainController.hostResolver)
            mainController.entries = entries
            mainController.dbFileManager = dbFileManager
            self.mainController.initAutofillEntries()
        }
    }
    
    private func getUserIdFromSharedSettings() -> String? {
        return sharedDefaults?.string(forKey: "userId")
    }
    
    private func getDebugEnabledFromSharedSettings() -> Bool {
        return sharedDefaults?.bool(forKey: "debugEnabled") ?? false
    }
    
    // userId will be nil if user has disabled biometrics (e.g. during integration testing)
    private func getKeyForUser(userId: String?) -> (ByteArray?, OSStatus?) {
        guard userId != nil else { return (nil,nil) }
        let name = Bundle.main.infoDictionary!["KeeVaultSharedBiometricStorageName"] as! String
        let accessGroup = Bundle.main.infoDictionary!["KeeVaultSharedDefaultAccessGroup"] as! String
        let iosKeychainServiceName = "flutter_biometric_storage"
        let query: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                    kSecAttrService as String: iosKeychainServiceName,
                                    kSecAttrAccount as String: name,
                                    kSecAttrAccessGroup as String: accessGroup,
                                    kSecMatchLimit as String: kSecMatchLimitOne,
                                    kSecReturnAttributes as String: true,
                                    kSecReturnData as String: true]
        
        var item: CFTypeRef?
        let status = SecItemCopyMatching(query as CFDictionary, &item)
        guard status != errSecItemNotFound else { return (nil,status) }
        guard status == errSecSuccess else { return (nil,status)}
        
        guard let existingItem = item as? [String : Any],
              let keyData = existingItem[kSecValueData as String] as? Data
        else {
            return (nil,nil)
        }
        
        guard let allCredentials =
                try? JSONDecoder().decode(Dictionary<String,ExpiringCachedCredentials>.self, from: keyData) else {
            return (nil,nil)
        }
        guard let credentials = allCredentials[userId!] else {
            return (nil,nil)
        }
        
        if (credentials.expiry < Date.now.millisecondsSinceUnixEpoch) {
            return (nil,nil)
        }
        return (ByteArray(base64Encoded: credentials.kdbxKdfResultBase64),nil)
        
    }
    
    /*
     Implement this method if your extension supports showing credentials in the QuickType bar.
     When the user selects a credential from your app, this method will be called with the
     ASPasswordCredentialIdentity your app has previously saved to the ASCredentialIdentityStore.
     Provide the password by completing the extension request with the associated ASPasswordCredential.
     If using the credential would require showing custom UI for authenticating the user, cancel
     the request with error code ASExtensionError.userInteractionRequired.
     
     override func provideCredentialWithoutUserInteraction(for credentialIdentity: ASPasswordCredentialIdentity) {
     let databaseIsUnlocked = true
     if (databaseIsUnlocked) {
     let passwordCredential = ASPasswordCredential(user: "j_appleseed", password: "apple1234")
     self.extensionContext.completeRequest(withSelectedCredential: passwordCredential, completionHandler: nil)
     } else {
     self.extensionContext.cancelRequest(withError: NSError(domain: ASExtensionErrorDomain, code:ASExtensionError.userInteractionRequired.rawValue))
     }
     }
     */
    
    /*
     Implement this method if provideCredentialWithoutUserInteraction(for:) can fail with
     ASExtensionError.userInteractionRequired. In this case, the system may present your extension's
     UI and call this method. Show appropriate UI for authenticating the user then provide the password
     by completing the extension request with the associated ASPasswordCredential.
     
     override func prepareInterfaceToProvideCredential(for credentialIdentity: ASPasswordCredentialIdentity) {
     }
     */
}
