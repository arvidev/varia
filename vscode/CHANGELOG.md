## 0.0.5

- Right-click a class in the editor: Turn Class into Feature… (`varia feature`) and Turn Class into Variant… (`varia adopt`).
- Auto Variant (wand icon): `varia fix` moves edits of shipped variants into a new variant on top of the newest; Check offers it when it fails. An edit of an older version that newer ones also run shows a quick pick: hotfix or new version.
- Mark Edit of Shipped Code (right-click a member): writes `// varia: hotfix <why>` or `// varia: new` above it.
- The tree shows the owner, ticket and expiry of each variant, and when release builds leave it out.

## 0.0.3

- Marketplace metadata: icon, banner, links.

## 0.0.1

- Features panel: every feature and variant with status, flag, app-version range and environment pins.
- Right-click a feature or variant folder: New Variant (entry file only or whole folder).
- Right-click a file of an old variant: Fork into Newer Variant.
- Running app: live features and flags of the app in the active Dart debug session, with overrides from the panel.
- Check and Cleanup from the panel toolbar.
