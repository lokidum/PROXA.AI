import Foundation

/// Small, conservative packs. A missing entry is safe, a wrong one is not.
/// Every menu path and shortcut here is unverified until checked on a real Mac.
extension AppPacks {
    static let builtIn = AppPacks(packs: [
        AppPack(version: 1, bundles: ["com.apple.finder"], hosts: [], name: "Finder",
                menus: [
                    "new folder": ["File", "New Folder"], "new window": ["File", "New Finder Window"],
                    "get info": ["File", "Get Info"], "undo": ["Edit", "Undo"], "copy": ["Edit", "Copy"],
                    "paste": ["Edit", "Paste"], "select all": ["Edit", "Select All"]],
                shortcuts: [
                    "new folder": "cmd+shift+n", "new window": "cmd+n", "get info": "cmd+i", "undo": "cmd+z",
                    "copy": "cmd+c", "paste": "cmd+v", "select all": "cmd+a", "find": "cmd+f",
                    "go to folder": "cmd+shift+g"],
                hints: ["Files are listed as rows or icons; select one before choosing a file command"],
                recipes: []),
        AppPack(version: 1, bundles: ["com.apple.Notes"], hosts: [], name: "Notes",
                menus: ["new note": ["File", "New Note"], "undo": ["Edit", "Undo"], "select all": ["Edit", "Select All"]],
                shortcuts: ["new note": "cmd+n", "undo": "cmd+z", "find": "cmd+f", "select all": "cmd+a",
                            "bold": "cmd+b", "italic": "cmd+i", "underline": "cmd+u"],
                hints: [], recipes: []),
        AppPack(version: 1, bundles: ["com.apple.Safari"], hosts: [], name: "Safari",
                menus: [
                    "new tab": ["File", "New Tab"], "new window": ["File", "New Window"],
                    "new private window": ["File", "New Private Window"], "reload": ["View", "Reload Page"],
                    "zoom in": ["View", "Zoom In"], "zoom out": ["View", "Zoom Out"],
                    "actual size": ["View", "Actual Size"], "back": ["History", "Back"]],
                shortcuts: [
                    "new tab": "cmd+t", "new window": "cmd+n", "new private window": "cmd+shift+n",
                    "reload": "cmd+r", "zoom in": "cmd+=", "zoom out": "cmd+minus",
                    "actual size": "cmd+0", "find": "cmd+f"],
                hints: [], recipes: []),
        AppPack(version: 1, bundles: ["com.google.Chrome"], hosts: [], name: "Google Chrome",
                menus: [
                    "new tab": ["File", "New Tab"], "new window": ["File", "New Window"],
                    "new incognito window": ["File", "New Incognito Window"], "zoom in": ["View", "Zoom In"], "zoom out": ["View", "Zoom Out"],
                    "actual size": ["View", "Actual Size"], "back": ["History", "Back"]],
                shortcuts: [
                    "new tab": "cmd+t", "new window": "cmd+n", "new incognito window": "cmd+shift+n",
                    "reload": "cmd+r", "zoom in": "cmd+=", "zoom out": "cmd+minus",
                    "actual size": "cmd+0", "find": "cmd+f"],
                hints: [], recipes: []),
        AppPack(version: 1, bundles: ["com.apple.mail"], hosts: [], name: "Mail",
                menus: [
                    "new message": ["File", "New Message"], "get new mail": ["Mailbox", "Get New Mail"],
                    "reply": ["Message", "Reply"], "undo": ["Edit", "Undo"]],
                shortcuts: ["new message": "cmd+n", "get new mail": "cmd+shift+n", "reply": "cmd+r", "undo": "cmd+z"],
                hints: ["Ask the person before finishing a message"], recipes: []),
        AppPack(version: 1, bundles: ["com.apple.TextEdit"], hosts: [], name: "TextEdit",
                menus: [
                    "new document": ["File", "New"], "undo": ["Edit", "Undo"], "select all": ["Edit", "Select All"]],
                shortcuts: ["new document": "cmd+n", "undo": "cmd+z", "find": "cmd+f", "select all": "cmd+a",
                            "bold": "cmd+b", "make plain text": "cmd+shift+t"],
                hints: [], recipes: []),
        AppPack(version: 1, bundles: ["com.apple.Preview"], hosts: [], name: "Preview",
                menus: [
                    "zoom in": ["View", "Zoom In"], "zoom out": ["View", "Zoom Out"],
                    "actual size": ["View", "Actual Size"], "zoom to fit": ["View", "Zoom to Fit"]],
                shortcuts: [
                    "zoom in": "cmd+=", "zoom out": "cmd+minus", "actual size": "cmd+0", "zoom to fit": "cmd+9", "find": "cmd+f"],
                hints: [], recipes: []),
        AppPack(version: 1, bundles: [], hosts: ["canva.com"], name: "Canva",
                menus: [:],
                shortcuts: ["undo": "cmd+z", "redo": "cmd+shift+z", "group": "cmd+g",
                            "ungroup": "cmd+shift+g"],
                hints: ["Text boxes must be double clicked before typing",
                        "There is no Mac menu bar for the design; use the buttons on the page"],
                recipes: []),
        AppPack(version: 1, bundles: [], hosts: ["docs.google.com"], name: "Google Docs",
                menus: [:],
                shortcuts: ["undo": "cmd+z", "redo": "cmd+shift+z", "find": "cmd+f", "bold": "cmd+b",
                            "italic": "cmd+i", "underline": "cmd+u", "select all": "cmd+a"],
                hints: ["The menus are inside the web page, not in the Mac menu bar"],
                recipes: [])
    ])
}
