# KeeAgent settings fixtures

Hand-made `KeeAgent.settings` documents for `test/ssh_agent/keeagent/`. None holds a real key: the `HostKey` texts are
placeholders (`AAAAC3NzaC1lZDI1NTE5AAAAIFixture...`), and the attachment names are examples.

They were generated once by a small Python script (kept out of the repository) that writes the bytes shown below. To
regenerate, re-create them with the same content. Each file is named for what it tests.

| File | Encoding | Covers |
|---|---|---|
| `keeagent_utf16le_constraints.bin` | UTF-16LE, no BOM, `<?xml ... encoding="utf-16"?>` | KeeAgent 0.13 style: one destination constraint with both host-key lists, `IsCA` true and false, and an unknown `Note` element under `Location` that holds a surrogate pair (U+1F600). |
| `keepassxc27_utf16le_bom.bin` | UTF-16LE with `FF FE` BOM | KeePassXC 2.7 style: only the 0.11-era fields, no constraint elements. |
| `keepassxc28_utf8.xml` | UTF-8, no BOM | KeePassXC 2.8 style: UTF-8 declaration, only the 0.11-era fields, explicit `false` for the Add and Remove defaults. |
| `minimal_utf16le.bin` | UTF-16LE, no BOM | Only `AllowUseOfSshKey`. Every other value must take KeeAgent's default. |
| `nil_unknown_utf8_bom.xml` | UTF-8 with `EF BB BF` BOM | `xsi:nil` on `LifetimeConstraintDuration`, `SelectedType`, `AttachmentName`, `FromHost` and `ToHost`; an unknown `Vendor` element before the first known element; an unknown `Extra` after `Location`; an unknown `Hint` inside a `ToHostKeys` wrapper. |
| `malformed_truncated_utf16le.bin` | UTF-16LE | The first 200 bytes of the constraints document: not well-formed XML. |
| `malformed_odd_length.bin` | UTF-16LE, no BOM | An odd number of bytes. |
| `malformed_bad_boolean_utf8.xml` | UTF-8 | `AllowUseOfSshKey` set to `maybe`. |
| `malformed_wrong_root.xml` | UTF-8 | Root element `Settings` rather than `EntrySettings`. |
| `malformed_doctype.xml` | UTF-8 | Contains a DOCTYPE with an internal entity. Refused, so entity expansion is never attempted. |

Element names and nesting follow KeeAgent's `EntrySettings.cs`, which has no XML name attributes. The root carries
`xmlns:xsd` and `xmlns:xsi`, as KeePassXC and .NET write them. Sources are listed at the top of
`lib/ssh_agent/keeagent/keeagent_settings.dart`.
