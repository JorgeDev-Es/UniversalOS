.pragma library

var topics = [
    {
        id: "first-agent",
        title: "Your first agent",
        glyph: "diamond",
        summary: "Set up an AI agent in Praxis, try a starter task, and stay in control.",
        keywords: "agent assistant praxis claude code setup starter task outbox stop everything",
        sections: [
            {
                heading: "1. Choose an agent",
                body: "Open **Praxis** and switch to **Assistant**. If no agent is ready yet, Tacit guides you through setup right there — or open **Settings → AI agents** at any time. Tacit recommends **Claude Code** as the clearest starting point, and other agents stay available underneath."
            },
            {
                heading: "2. Try a starter task on your own files",
                body: "Pick one of the four starter tasks (such as organizing Downloads, summarizing a document, finding large files, or catching up on recent notes). While it works, Praxis shows **Doing**, then **Done** when finished."
            },
            {
                heading: "3. Undo or stop at any time",
                body: "File edits made through Tacit actions can be reversed with **Put back**. Actions that leave your computer (sending a message or email) wait in **Needs you** until you say yes, and destructive or spending actions can never be set to **Always allow**. Press **Stop everything** to halt all active work immediately."
            }
        ]
    },
    {
        id: "files-put-back",
        title: "Files & Put back",
        glyph: "folder",
        summary: "Browse folders in Files, recover items from Trash, and put back agent changes.",
        keywords: "files pinax folder rename trash put back undo delete preview drives",
        sections: [
            {
                heading: "Everyday file actions",
                body: "Press **Super+E** to open **Files**. Click a file to preview it, press **F2** or right-click to rename (file endings like .txt stay preserved unless you change them), and move unwanted files to **Trash**."
            },
            {
                heading: "Trash stays safe",
                body: "Trash shows only items you moved there. Choose **Put back** to restore a file to its original folder, or confirm **Delete for good** when you are sure."
            },
            {
                heading: "Putting back agent edits",
                body: "When an agent changes files on your computer in **Praxis**, open the finished card under **Today** or **Earlier** and press **Put back** to restore the files from before that turn."
            }
        ]
    },
    {
        id: "apps",
        title: "Finding apps",
        glyph: "storefront",
        summary: "Install everyday apps, see everything installed, and remove apps cleanly.",
        keywords: "apps store install remove installed web app flathub spotify discord zoom",
        sections: [
            {
                heading: "Browse and install",
                body: "Open **Apps** from the dock or Palette. Click any app to open its page and select **Get**. Tacit installs fast sandboxed native bundles first, and marks web apps (opened in dedicated Thyris windows) and optional Flathub apps plainly."
            },
            {
                heading: "See every installed app",
                body: "Open **Installed** in **Apps** to view everything installed on this computer, search by name, open an app, or remove it in place."
            }
        ]
    },
    {
        id: "updates-rollback",
        title: "Updates & rollback",
        glyph: "update",
        summary: "Stay up to date without surprises, and roll back if an update ever causes trouble.",
        keywords: "updates tonight restart restore point rollback reset defaults settings",
        sections: [
            {
                heading: "Quiet updates that never catch you off guard",
                body: "When updates are ready, a gentle notice appears in the panel pop-up. Choose **Update tonight** (runs at 03:00 while plugged in, locked, idle, and with no agent working) or **Update now** to install on restart."
            },
            {
                heading: "See what will change",
                body: "Open **Settings → About → Updates** to review System updates separately from Apps. Apps from outside Tacit's own set are clearly marked."
            },
            {
                heading: "Restore point and resetting settings",
                body: "Before every update, Tacit records a restore point (and a read-only system snapshot on Btrfs). If anything ever feels wrong after an update, choose the previous restore point from the startup menu. To reset appearance and shell settings without touching your files or accounts, use **Settings → About → Reset & rollback**."
            }
        ]
    },
    {
        id: "moving-in",
        title: "Moving from Windows/Mac",
        glyph: "drive_file_move",
        summary: "Bring over Documents, Pictures, Music, Downloads, bookmarks, and passwords.",
        keywords: "windows mac migrate move usb drive bookmarks passwords csv html thyris",
        sections: [
            {
                heading: "Copy your folders safely",
                body: "Plug in your backup drive or USB stick and open **Move into Tacit** (Welcome). Pick your drive under **USB drive** or select **Choose folder…** — Tacit checks what can be copied automatically before you select **Move files into Tacit**. Existing files are never overwritten and unsafe links are skipped."
            },
            {
                heading: "Bring browser bookmarks and passwords",
                body: "Export bookmarks as an HTML file (or passwords as a CSV file) from Chrome, Safari, Edge, or Firefox, then open **Also import browser bookmarks or passwords** in **Move into Tacit** to bring them into **Tacit Browser** (Thyris). Imported password files are stored readable only by your user account."
            }
        ]
    },
    {
        id: "shortcuts",
        title: "Keyboard shortcuts",
        glyph: "keyboard",
        summary: "Essential keys for moving around Tacit, and how to change any shortcut.",
        keywords: "keyboard shortcuts hotkeys super palette notch files settings close window",
        sections: [
            {
                heading: "Everyday keys",
                body: "**Super** opens the Palette to search apps, files, and actions. **Super+Space** opens the Notch. **Super+E** opens Files, **Super+W** opens Browser (Thyris), **Super+I** opens Settings, **Super+Shift+S** takes an area screenshot, and **Super+Q** closes the focused window."
            },
            {
                heading: "Make shortcuts yours",
                body: "Open **Settings → Keyboard & touchpad → Shortcuts**. Select any row and press the new keys; Tacit warns if another shortcut uses them and lets you undo or return to Tacit's keys at any time."
            }
        ]
    },
    {
        id: "fixing-basics",
        title: "Wi-Fi, sound & screen",
        glyph: "tune",
        summary: "Quick checks when Wi-Fi, audio, brightness, or text size need a hand.",
        keywords: "wifi network vpn sound audio volume ear protection brightness screen scale text size",
        sections: [
            {
                heading: "Wi-Fi and VPN",
                body: "Open **Settings → Network** or the Control panel (**Super+N**) to pick a network, forget a saved password, or check a wired connection."
            },
            {
                heading: "Sound and ear protection",
                body: "In **Settings → Sound**, choose your Speakers or Headphones and adjust the volume limit. Ear protection stops accidental sudden jumps while letting you drag the slider smoothly."
            },
            {
                heading: "Screen scale, brightness & larger text",
                body: "In **Settings → Display & power**, change brightness, screen scale (changes revert automatically after 15 seconds unless you press **Keep**), or pick Smaller / Standard / Larger / Largest under **Text size**."
            }
        ]
    },
    {
        id: "privacy-legal",
        title: "Privacy & licences",
        glyph: "shield",
        summary: "What stays on your computer, what goes to your agent provider, and software licences.",
        keywords: "privacy terms legal licence license data telemetry metrics relay clef",
        sections: [
            {
                heading: "What stays local",
                body: "Your files, local search index, Settings, keyring secrets, and Praxis task history, outbox, and memory stay strictly on your computer."
            },
            {
                heading: "What leaves your computer",
                body: "When you ask an AI agent to work on something, the conversation goes to the AI provider you signed in to (such as Anthropic, OpenAI, or Google) under your own account and their privacy policy. Tacit's optional Clef relay stores zero user text and keeps local rules primary by default."
            },
            {
                heading: "Opt-in metrics & open licences",
                body: "Anonymous launch metrics are off by default and never collect filenames, prompts, emails, or IP addresses. Tacit is shipped with open-source components including Quickshell, Hyprland, Qt, and Arch Linux packages; full licence and terms documents are included in docs/legal/."
            }
        ]
    }
];

function filterTopics(query) {
    var q = String(query || "").trim().toLowerCase();
    if (!q.length) return topics;
    var words = q.split(/\s+/).filter(function(w) { return w.length > 0; });
    return topics.filter(function(t) {
        var hay = (t.title + " " + t.summary + " " + t.keywords + " "
            + t.sections.map(function(s) { return s.heading + " " + s.body; }).join(" ")).toLowerCase();
        return words.every(function(w) { return hay.indexOf(w) >= 0; });
    });
}

function topicById(id) {
    for (var i = 0; i < topics.length; i++) {
        if (topics[i].id === id) return topics[i];
    }
    return topics[0];
}
