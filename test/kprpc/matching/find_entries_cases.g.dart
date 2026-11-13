// GENERATED from test/kprpc/golden/index.json (every FindEntries case that runs against one vault).
// Do not edit by hand. Regenerate it with tool/kprpc_golden/run.sh (tool/kprpc_golden/generate_cases.dart).
//
// Each case: golden file name (a key of kprpcGolden), the fixture vault name, and the FindEntries params
// as the JSON text of the request array: [urls, requireFullUrlMatches, uuid, dbFileName, freeTextSearch, username].
// Skipped, not in this list: find-both-01-urls-all-open.json, find-both-02-urls-db-selected.json (two databases open in one KeePass).

const List<({String file, String vault, String params})> kprpcFindEntriesGoldenCases = [
  (
    file: 'find-01-exact-query-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/signin?tenant=1"],true,"","","",""]',
  ),
  (
    file: 'find-02-exact-query-partial.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/signin?tenant=1"],false,"","","",""]',
  ),
  (
    file: 'find-03-no-query-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/signin"],true,"","","",""]',
  ),
  (
    file: 'find-04-no-query-partial.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/signin"],false,"","","",""]',
  ),
  (
    file: 'find-05-other-path-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/forgot"],true,"","","",""]',
  ),
  (
    file: 'find-06-other-path-partial.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/forgot"],false,"","","",""]',
  ),
  (
    file: 'find-07-other-port-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com:8443/signin"],true,"","","",""]',
  ),
  (
    file: 'find-08-other-port-partial.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com:8443/signin"],false,"","","",""]',
  ),
  (
    file: 'find-09-subdomain-partial.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://sub.app.example.com/signin"],false,"","","",""]',
  ),
  (
    file: 'find-10-subdomain-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://sub.app.example.com/signin"],true,"","","",""]',
  ),
  (
    file: 'find-11-registrable-partial.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://other.example.com/"],false,"","","",""]',
  ),
  (
    file: 'find-12-registrable-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://other.example.com/"],true,"","","",""]',
  ),
  (
    file: 'find-13-ip-exact.json',
    vault: 'kprpc-main.kdbx',
    params: '[["http://192.168.1.10:8080/admin"],false,"","","",""]',
  ),
  (file: 'find-14-ip-other.json', vault: 'kprpc-main.kdbx', params: '[["http://192.168.1.11/"],false,"","","",""]'),
  (
    file: 'find-15-file-url-exact.json',
    vault: 'kprpc-main.kdbx',
    params: '[["file:///home/user/doc.html"],false,"","","",""]',
  ),
  (
    file: 'find-16-file-url-other.json',
    vault: 'kprpc-main.kdbx',
    params: '[["file:///home/user/other.html"],false,"","","",""]',
  ),
  (
    file: 'find-17-data-url-dropped.json',
    vault: 'kprpc-main.kdbx',
    params: '[["data:text/html;base64,PGh0bWw+","https://app.example.com/signin?tenant=1"],false,"","","",""]',
  ),
  (
    file: 'find-18-idn-unicode.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://bücher.example/"],false,"","","",""]',
  ),
  (
    file: 'find-19-idn-punycode.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://xn--bcher-kva.example/"],false,"","","",""]',
  ),
  (
    file: 'find-20-regex-include-match.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://regex.example.com/login"],false,"","","",""]',
  ),
  (
    file: 'find-21-regex-include-miss.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://regex.example.com/logout"],false,"","","",""]',
  ),
  (
    file: 'find-22-exclusion-allowed.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://excluded.example.com/login"],false,"","","",""]',
  ),
  (
    file: 'find-23-exclusion-regex.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://excluded.example.com/admin"],false,"","","",""]',
  ),
  (
    file: 'find-24-exclusion-blocked-url.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://excluded.example.com/blocked"],false,"","","",""]',
  ),
  (
    file: 'find-25-username-filter-match.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://other.example.com/"],false,"","","","alice"]',
  ),
  (
    file: 'find-26-username-filter-miss.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://other.example.com/"],false,"","","","nobody"]',
  ),
  (
    file: 'find-27-uuid-v2-all.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"86189EDA0E20166F31B04C1E8E1284D8","","",""]',
  ),
  (
    file: 'find-28-uuid-hidden.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"0D977D97152CF97D5E30F0863FCF7FC5","","",""]',
  ),
  (file: 'find-29-freetext-username.json', vault: 'kprpc-main.kdbx', params: '[[],false,"","","alice",""]'),
  (file: 'find-30-freetext-hidden-title.json', vault: 'kprpc-main.kdbx', params: '[[],false,"","","Hidden entry",""]'),
  (
    file: 'find-31-client-matchers-exact.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/signin?tenant=1"],false,"","","",""]',
  ),
  (
    file: 'find-32-refs-client-matchers-regisrable.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://other.example.com/"],false,"","","",""]',
  ),
  (
    file: 'find-33-icon-refs-path.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://app.example.com/forgot"],false,"","","",""]',
  ),
  (file: 'find-34-freetext-client-matchers.json', vault: 'kprpc-main.kdbx', params: '[[],false,"","","Basic",""]'),
  (
    file: 'find-35-uuid-client-matchers.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"86189EDA0E20166F31B04C1E8E1284D8","","",""]',
  ),
  (
    file: 'find-36-uuid-v1-only.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"CA004B955585FD6FE5B8EE78D6DEBF2C","","",""]',
  ),
  (
    file: 'find-37-uuid-no-config.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"F4DCCB68837B2DB075B95CB2FC3B722B","","",""]',
  ),
  (
    file: 'find-38-uuid-expiring.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"9420DA177159056FC2E154A01488F201","","",""]',
  ),
  (
    file: 'find-39-uuid-placeholders.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"359389C1A44AA8261A4F816354127AB7","","",""]',
  ),
  (
    file: 'find-40-uuid-multipage.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"91B1D0640566EF34A245B572A00F9A82","","",""]',
  ),
  (
    file: 'find-41-two-urls-regex-and-exact.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://regex.example.com/login","https://app.example.com/signin?tenant=1"],false,"","","",""]',
  ),
  (
    file: 'find-42-http-vs-https.json',
    vault: 'kprpc-main.kdbx',
    params: '[["http://www.example.com/login"],false,"","","",""]',
  ),
  (
    file: 'find-43-uuid-of-custom-icon.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"41E734FA71E576FBF00CD8818CA86116","","",""]',
  ),
  (
    file: 'find-44-recycle-bin-uuid.json',
    vault: 'kprpc-main.kdbx',
    params: '[[],false,"3610038B25E69C2C5CD6ADC3E2EB8052","","",""]',
  ),
  (
    file: 'find-45-recycle-bin-url.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://trash.example.com/"],false,"","","",""]',
  ),
  (file: 'find-47-freetext-no-url.json', vault: 'kprpc-main.kdbx', params: '[[],false,"","","nourl-user",""]'),
  (
    file: 'find-46-domain-root-full.json',
    vault: 'kprpc-main.kdbx',
    params: '[["https://www.example.com/"],true,"","","",""]',
  ),
  (
    file: 'find-ov-01-exact-override-subpath.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[["https://login.example.org/home"],false,"","","",""]',
  ),
  (
    file: 'find-ov-02-exact-override-root.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[["https://login.example.org/"],false,"","","",""]',
  ),
  (
    file: 'find-ov-03-hostname-override-same-host.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[["https://www.example.net/x"],false,"","","",""]',
  ),
  (
    file: 'find-ov-04-hostname-override-other-host.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[["https://api.example.net/"],false,"","","",""]',
  ),
  (
    file: 'find-ov-05-uuid-placeholder-enabled.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[[],false,"A4043827359406AF0FB5C931B30E6E52","","",""]',
  ),
  (
    file: 'find-ov-06-uuid-placeholder-field-disabled.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[[],false,"A4B4A20E198703FFA8C4D85C8E5847CE","","",""]',
  ),
  (file: 'find-ov-07-freetext-username.json', vault: 'kprpc-overrides.kdbx', params: '[[],false,"","","org-user",""]'),
  (
    file: 'find-ov-08-domain-default-root.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[["https://www.example.com/"],true,"","","",""]',
  ),
  (
    file: 'find-ov-09-domain-default-subpath.json',
    vault: 'kprpc-overrides.kdbx',
    params: '[["https://www.example.com/x"],false,"","","",""]',
  ),
  (
    file: 'find-48-uuid-leak-pwned-count.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"9AB9650713025C812E5242043C9F40FA","","",""]',
  ),
  (
    file: 'find-49-uuid-leak-pwned.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"0A178649991BEB7700DB470D83B0E3B7","","",""]',
  ),
  (
    file: 'find-50-uuid-leak-secure.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"4640D33E9C33E6DFA8651CA67EEC0AD5","","",""]',
  ),
  (
    file: 'find-51-uuid-leak-excluded.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"272E6148CA748992B33C680772430F6F","","",""]',
  ),
  (
    file: 'find-52-uuid-leak-absent.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"8F662230898089AB67C5CCD28306348C","","",""]',
  ),
  (
    file: 'find-53-uuid-leak-pwned-other-case.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"1C7432ACDA9F47FA65B09457059300EB","","",""]',
  ),
  (
    file: 'find-54-uuid-leak-text-after-pwned.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"E8CDC278DB4B33D970D2C8CD9D877576","","",""]',
  ),
  (
    file: 'find-55-uuid-leak-count-too-large.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"9FCE92196801F01A8AE56540388F6879","","",""]',
  ),
  (
    file: 'find-56-uuid-leak-unrecognised-suffix.json',
    vault: 'kprpc-leakstatus.kdbx',
    params: '[[],false,"BE178BA9E5E4F30B3C837FFDC423F8BD","","",""]',
  ),
];
