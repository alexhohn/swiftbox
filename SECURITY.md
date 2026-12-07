# Security policy

## Supported versions

Security fixes go into the latest version on the App Store and into `main`.

## Reporting a vulnerability

Please **do not open a public issue** for a security problem.

Report it privately through GitHub: [Security › Report a vulnerability](https://github.com/alexhohn/swiftbox/security/advisories/new). Include the app version, the iOS version, the steps to reproduce and what an attacker could do.

SwiftBox is maintained by one person in their spare time: you will get an answer as soon as possible. Once a fix is released, the advisory is published and you are credited if you wish.

Useful context: SwiftBox stores the session token in the iOS Keychain, keeps an offline cache in the app's Application Support folder (excluded from backups), and only talks to the Homebox server the user enters. Problems in the Homebox server itself belong to [sysadminsmedia/homebox](https://github.com/sysadminsmedia/homebox/security).
