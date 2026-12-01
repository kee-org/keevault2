import Foundation
import AuthenticationServices
import LocalAuthentication
import KdbxSwift
import DomainParser
import Punycode

class KeeVaultViewController: UIViewController, AddOrEditEntryDelegate {
    weak var selectionDelegate: EntrySelectionDelegate?
    var domainParser: DomainParser!
    var dbFileManager: DatabaseFileManager!
    var sharedDefaults: UserDefaults?
    var entries: [Entry]?
    var authenticatedContext: LAContext?
    var requests: [KPRPCUrlRequest] = []
    var matchSettings = KPRPCDatabaseSettings.defaults
    weak var entryListVC: EntryListViewController?
    var spinner = SpinnerViewController()
    
    override func loadView() {
        super.loadView()
        addSpinnerView()
    }
    
    private func addSpinnerView() {
        addChild(spinner)
        spinner.view.frame = view.frame
        view.addSubview(spinner.view)
        spinner.didMove(toParent: self)
    }
    
    private func warnOfBadApp() {
        if (requests.isEmpty) {
            self.view.subviews[0].subviews[1].isHidden = false
        }
    }
    
    @IBAction func cancel(_ sender: AnyObject?) {
        self.selectionDelegate?.cancel()
    }
    
    func create(title: String, username: String, password: String) {
        let db = dbFileManager.database!
        guard let root = db.root else {
            fatalError("User database has no root group")
        }
        let entry = root.createEntry()
        entry.setField(name: "Password", value: password, isProtected: true)
        entry.setField(name: "UserName", value: username)
        entry.setField(name: "Title", value: title)
        
        addRequestUrl(to: entry)
        
        entry.setModified()
        dbFileManager.saveToFile(db: db)
        let passwordCredential = ASPasswordCredential(user: entry.rawUserName, password: entry.rawPassword )
        self.selectionDelegate?.selected(credentials: passwordCredential)
    }
    
    func update(title: String, username: String, password: String, newUrl: Bool, entryIndex: Int) {
        let entry = entries![entryIndex]
        guard let db = entry.database else {
            fatalError("Invalid entry found while saving new URL")
        }
        if (password.isNotEmpty) {
            entry.setField(name: "Password", value: password, isProtected: true)
        }
        entry.setField(name: "UserName", value: username)
        entry.setField(name: "Title", value: title)
        
        if (newUrl) {
            addRequestUrl(to: entry)
        }
        
        entry.setModified()
        dbFileManager.saveToFile(db: db)
        let passwordCredential = ASPasswordCredential(user: entry.rawUserName, password: entry.rawPassword )
        self.selectionDelegate?.selected(credentials: passwordCredential)
    }
    
    override func prepare(for segue: UIStoryboardSegue, sender: Any?) {
        if segue.identifier == "newEntrySegue" {
            let destinationVC = segue.destination as! NewEntryViewController
            destinationVC.addOrEditEntryDelegate = self
            destinationVC.defaultTitle = requests.first?.host ?? ""
        } else if segue.identifier == "embeddedEntryListSegue" {
            let destinationVC = segue.destination as! EntryListViewController
            destinationVC.selectionDelegate = self
            destinationVC.addOrEditEntryDelegate = self
            entryListVC = destinationVC
        }
    }
    
    func initAutofillEntries () {
        let entries = getGroupedOrderedItems()
        entryListVC?.initAutofillEntries(entries: entries)
        warnOfBadApp()
        spinner.willMove(toParent: nil)
        spinner.view.removeFromSuperview()
        spinner.removeFromParent()
    }
    
    func initWithAuthError (message: String) {
        
        spinner.willMove(toParent: nil)
        spinner.view.removeFromSuperview()
        spinner.removeFromParent()
        // Create the action buttons for the alert.
        let defaultAction = UIAlertAction(title: "OK",
                                          style: .default) { (action) in
            // Respond to user selection of the action.
            self.cancel(nil)
        }
        let alert = UIAlertController(title: "Full Kee Vault authorisation required",
                                      message: message,
                                      preferredStyle: .alert)
        alert.addAction(defaultAction)
        
        self.present(alert, animated: true) {
            // The alert was presented
        }
    }
    
    private func getGroupedOrderedItems ()
    -> [PriorityCategory: [KeeVaultAutofillEntry]] {
        var autofillEntries: [String: KeeVaultAutofillEntry] = [:]
        let resolver = hostResolver
        for index in entries!.indices {
            let entry = entries![index]
            
            let (priority, server) = KPRPCUrlMatcher.priority(
                for: entry as! Entry2, requests: requests, settings: matchSettings, resolver: resolver)
            autofillEntries[entry.uuid.uuidString] = KeeVaultAutofillEntry(entryIndex: index, server: server, title: entry.rawTitle, lowercaseUsername: entry.rawUserName.lowercased(), lowercaseTitle: entry.rawTitle.lowercased(), username: entry.rawUserName,  priority: priority)
        }
        
        // Assuming sort order is preserved when items are extracted to their groups
        // but if not, will have to run the sort a few times instead, after grouping
        let sortedEntries = autofillEntries.map({$0.value}).sorted { e1, e2 in
            guard e1.priority == e2.priority else {
                if (e1.priority == 0) { return false }
                if (e2.priority == 0) { return true }
                return e1.priority < e2.priority
            }
            
            return e1.lowercaseTitle < e2.lowercaseTitle
        }
        let grouped = Dictionary<PriorityCategory,[KeeVaultAutofillEntry]>(grouping: sortedEntries,
                                                                           by: {
            if $0.priority == 0 || $0.priority == 1000 {return PriorityCategory.none}
            else if $0.priority == 1 {return PriorityCategory.exact}
            return PriorityCategory.close
        })
        return grouped
    }
    
    /// Punycode conversion and registrable domain lookup for hosts. The lookup takes the punycode form.
    var hostResolver: KPRPCHostResolver {
        let parser: DomainParser = domainParser
        return KPRPCHostResolver(
            asciiHost: { $0.precomposedStringWithCanonicalMapping.idnaEncoded },
            registrableDomain: { host in
                guard let unicodeHost = host.idnaDecoded,
                      let domain = parser.parse(host: unicodeHost)?.domain else {
                    return nil
                }
                return domain.idnaEncoded
            })
    }
    
    /// Makes the entry match the first request. Does nothing if the entry blocks any of the requests.
    @discardableResult
    private func addRequestUrl(to entry: Entry) -> Bool {
        return (entry as! Entry2).addKeeUrl(
            for: requests, settings: matchSettings, resolver: hostResolver)
    }
    
    private func saveUrlToEntry(entry: Entry) {
        guard let db = entry.database else {
            fatalError("Invalid entry found while saving new URL")
        }
        guard addRequestUrl(to: entry) else {
            return
        }
        entry.setModified()
        dbFileManager.saveToFile(db: db)
        
        // Eventually we may have a background service manage all the merging and potential
        // remote file access, in which case we need to use UserDefaults observers to track
        // when a merge from autofill is required (e.g.
        // https://stackoverflow.com/questions/60104060/ios-notify-today-extension-for-core-data-changes-in-the-main-app)
        //    sharedDefaults!["LastChangeAutofillTimestamp"] = Date()
    }
}

extension KeeVaultViewController: RowSelectionDelegate {
    func selected(entryIndex: Int, newUrl: Bool) {
        let entry = entries![entryIndex]
        let passwordCredential = ASPasswordCredential(user: entry.rawUserName, password: entry.rawPassword )
        if (newUrl) {
            saveUrlToEntry(entry: entry)
        }
        self.selectionDelegate?.selected(credentials: passwordCredential)
    }
}

protocol EntrySelectionDelegate: AnyObject {
    func selected(credentials: ASPasswordCredential)
    func cancel()
}

protocol RowSelectionDelegate: AnyObject {
    func selected(entryIndex: Int, newUrl: Bool)
}

protocol AddOrEditEntryDelegate: AnyObject {
    func create(title: String, username: String, password: String)
    func update(title: String, username: String, password: String, newUrl: Bool, entryIndex: Int)
}
