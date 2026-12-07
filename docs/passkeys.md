# Passkeys in Kee Vault

Status: unreleased. The version number is not set yet.

## What Kee Vault does with passkeys

With the Kee browser extension connected, Kee Vault can create and use passkeys (ES256) for sites that support them. Each passkey is saved as an ordinary entry in your vault, so it is stored, synced and backed up with the rest of the vault.

- **Create:** when a site asks you to register a passkey, the extension can save the new passkey in the vault. The save is written to the vault file before Kee reports success.
- **Sign in:** when a site asks for a passkey, the extension uses a matching passkey from the vault. Kee Vault never opens or unlocks itself for this. If the vault is locked, Kee does not offer passkeys until you unlock it.
- **Imported passkeys:** passkeys stored in KeePassXC-style attributes, for example from an import, are kept in their entries and can be used the same way.

## Turning passkeys off

Passkeys are on by default. To turn them off, open **Settings**, then the **Kee** section, and switch off **Allow the Kee browser extension to use passkeys stored in this vault**. Kee then stops offering passkeys to the extension. Your existing passkey entries are not changed or deleted.

## Viewing and removing a passkey

An entry that holds a passkey shows a **Passkey** section in the entry editor. It shows the site, the username and when the passkey was created. The private key is never shown.

To remove a passkey, choose **Remove passkey** and save the entry. The site will no longer accept that passkey, and the entry's other fields and its history are kept. Removing a passkey on one device and then editing the same entry on another device can bring the passkey back, because a sync merges the whole entry. If you remove a passkey, check the entry on your other devices.

## Notes

- Passkey entries are normal vault entries, stored in the same KeePassXC-compatible attributes that KeePassXC uses for passkeys.
- Keep your vault backed up. A passkey that the site has accepted is only as safe as the vault that holds it.
