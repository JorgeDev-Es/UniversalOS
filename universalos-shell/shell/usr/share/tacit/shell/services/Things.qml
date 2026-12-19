pragma Singleton
import QtQuick
import Quickshell
import Quickshell.Io
import qs
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.widgets   // DropShelf

/**
 * The one object every surface shows: a file (or folder) as the desktop knows it. Given a
 * path, `describe` says what it is (kind, glyph), what to call it (its origin title over its
 * file name), and what is true of it (origin, age); `actions` lists what can be done with it
 * here, in the same order everywhere: open, open in Graphis, show in Files, park on the shelf,
 * hand to Claude, send to the phone, copy the path or its folder's, forget where it came from. The notch's rows, a
 * notification's file, a palette result and a Files row all ask this, so a download is the
 * same thing with the same actions wherever you meet it.
 */
Singleton {
    id: root

    readonly property var kinds: ({
        "image": ["png", "jpg", "jpeg", "webp", "gif", "bmp", "svg", "avif", "heic", "heif", "tiff", "tif", "ico"],
        "video": ["mp4", "mkv", "webm", "mov", "avi", "m4v"],
        "audio": ["mp3", "flac", "ogg", "opus", "wav", "m4a", "aac"],
        "pdf": ["pdf"],
        "doc": ["doc", "docx", "odt", "rtf", "xls", "xlsx", "ods", "ppt", "pptx", "odp", "epub"],
        "archive": ["zip", "tar", "tgz", "tbz", "tbz2", "txz", "tzst", "tlz", "gz", "bz2", "bz", "xz", "zst", "lz", "lzma", "lz4", "7z", "rar", "iso", "cab", "cpio", "deb", "rpm", "xar", "lha", "lzh"],
        "code": ["qml", "js", "ts", "py", "sh", "fish", "lua", "c", "h", "cpp", "rs", "go", "java", "kt", "swift", "css", "html", "htm", "json", "toml", "yaml", "yml", "nix", "frag", "vert", "glsl", "wgsl"],
        "sheet": ["csv", "tsv", "ods", "xls", "xlsx"],
        "text": ["txt", "md", "log", "conf", "ini", "cfg"]
    })

    function kindOf(path) {
        if ((path ?? "").endsWith("/"))
            return "folder";
        const base = (path ?? "").split("/").pop();
        const dot = base.lastIndexOf(".");
        const ext = dot > 0 ? base.slice(dot + 1).toLowerCase() : "";
        if (!ext)
            return "file";
        for (const k in root.kinds)
            if (root.kinds[k].includes(ext))
                return k;
        return "file";
    }

    function glyphFor(kind) {
        switch (kind) {
        case "folder": return "folder";
        case "image": return "image";
        case "video": return "movie";
        case "audio": return "music_note";
        case "pdf": return "picture_as_pdf";
        case "doc": return "description";
        case "sheet": return "table_chart";
        case "archive": return "inventory_2";
        case "code": return "code";
        case "text": return "description";
        }
        return "draft";
    }

    // { path, name, kind, glyph, title, origin, from, at }
    function describe(path) {
        const p = path ?? "";
        const name = p.replace(/\/$/, "").split("/").pop();
        const kind = root.kindOf(p);
        const origin = Origins.originFor(p);
        const title = origin?.title ?? "";
        return {
            "path": p,
            "name": name,
            "kind": kind,
            "glyph": root.glyphFor(kind),
            "title": title.length > 0 ? title : name,
            "origin": origin,
            "from": Origins.describe(p),
            "at": origin?.at ?? 0
        };
    }

    // The phone, when one is connected and reachable (services/PhoneLink.qml), by name.
    readonly property string phoneId: PhoneLink.phoneId
    readonly property string phoneName: PhoneLink.phoneName
    readonly property bool phoneReachable: PhoneLink.phoneReachable

    // [{ id, label, glyph, run }]
    function actions(path) {
        const t = root.describe(path);
        const list = [];
        if (root.isLauncher(path)) {
            list.push({ "id": "start", "label": "Start", "glyph": "play_arrow", "run": () => root.start(path) });
            list.push({ "id": "open", "label": "Open as text", "glyph": "code", "run": () => root.openInCode(path, false) });
        } else {
            list.push({ "id": "open", "label": "Open", "glyph": "open_in_new", "run": () => root.open(path) });
        }
        // The desktop's own editor, from wherever you met the file: a folder opens as a project,
        // a file at its first line - the two entry points the Claude app's rows already use.
        if (t.kind === "folder" || t.kind === "code" || t.kind === "text" || t.kind === "file")
            list.push({ "id": "code", "label": "Open in Graphis", "glyph": "code", "run": () => root.openInCode(path, t.kind === "folder") });
        if (t.kind === "archive")
            list.push({ "id": "extract", "label": "Unpack here", "glyph": "unarchive", "run": () => root.extract(path) });
        list.push({ "id": "show", "label": "Show in Files", "glyph": "folder_open", "run": () => root.reveal(path) });
        // Not a folder: the daemon sends files. Before a phone is connected it leads to the phone's page in Files.
        if (t.kind !== "folder")
            list.push({ "id": "phone", "label": PhoneLink.menuWords, "glyph": "smartphone", "run": () => root.toPhone(path) });
        if (!DropShelf.items.includes(path))
            list.push({ "id": "park", "label": "Park on the shelf", "glyph": "stacks", "run": () => DropShelf.addItems(["file://" + encodeURI(path)]) });
        list.push({ "id": "hand", "label": "Hand to Praxis", "glyph": "smart_toy", "run": () => root.hand(path) });
        if (t.kind === "image")
            list.push({ "id": "wallpaper", "label": "Set as wallpaper", "glyph": "wallpaper", "run": () => Wallpapers.apply(path) });
        list.push({ "id": "path", "label": "Copy path", "glyph": "content_copy", "run": () => root.copyPath(path) });
        // the folder that holds it, to paste into Pinax's search or a terminal
        if (t.kind !== "folder")
            list.push({ "id": "folderpath", "label": "Copy folder location", "glyph": "folder_copy", "run": () => root.copyPath(Files.parent(path)) });
        if (t.origin)
            list.push({ "id": "forget", "label": "Forget where it came from", "glyph": "visibility_off", "run": () => Origins.forget(path) });
        return list;
    }

    // Nothing may be able to open a file: no application declares its type, a symlink dangles,
    // a file cannot be read. Detached, xdg-open's exit was never seen and a double-click that
    // did nothing looked like a click that never registered - so one open at a time is watched
    // and whoever asked is told why.
    signal openFailed(string path, string reason)
    // A launcher (a .desktop file) double-clicked starts its app when it is marked as a program (the executable bit, as
    // GNOME and KDE ask): one that came from a download opens as text in Graphis until then (no app opens a launcher
    // for xdg-open). Start in its menu runs it either way.
    function open(path) {
        if (root.isLauncher(path)) {
            launcherCheck.path = path;
            launcherCheck.running = true;
            return;
        }
        root.openFile(path);
    }
    Process {
        id: launcherCheck
        property string path: ""
        command: ["test", "-x", launcherCheck.path]
        onExited: code => code === 0 ? root.start(launcherCheck.path) : root.openInCode(launcherCheck.path, false)
    }
    function isLauncher(path) {
        return /\.desktop$/i.test(path ?? "");
    }
    // its app in its own scope, as the dock and the launcher start apps (AppScope), and detached as they are: a watched
    // process takes the app it started down with it when it ends. Without the runner, as it is
    function start(path) {
        const name = path.split("/").pop().replace(/\.desktop$/i, "");
        Quickshell.execDetached(["bash", "-c", '[ -x "$0" ] && exec "$0" "$@"; shift; exec "$@"', AppScope.runner, name, "gio", "launch", path]);
    }
    // Generic desktop utilities replaced by Tacit's own native suite (Pinax, Viewer, Graphis, Activity, Settings, Help).
    // Even if a pre-existing ~/.config/mimeapps.list still points at Nautilus or GNOME Text Editor, Tacit opens itself;
    // genuine user-chosen third-party apps (VLC, GIMP, LibreOffice, mpv, VS Code) are always honored.
    readonly property var suppressedDesktopIds: ({
        "org.gnome.nautilus.desktop": true, "org.gnome.files.desktop": true,
        "nautilus-autorun-software.desktop": true, "yazi-terminal.desktop": true,
        "org.kde.dolphin.desktop": true, "thunar.desktop": true, "nemo.desktop": true,
        "pcmanfm.desktop": true, "pcmanfm-qt.desktop": true, "caja.desktop": true, "yazi.desktop": true,
        "org.gnome.fileroller.desktop": true, "file-roller.desktop": true,
        "org.kde.ark.desktop": true, "engrampa.desktop": true, "xarchiver.desktop": true,
        "org.gnome.texteditor.desktop": true, "org.gnome.gedit.desktop": true,
        "org.kde.kate.desktop": true, "org.kde.kwrite.desktop": true,
        "mousepad.desktop": true, "pluma.desktop": true, "xed.desktop": true,
        "org.gnome.loupe.desktop": true, "org.gnome.eog.desktop": true,
        "org.kde.gwenview.desktop": true, "feh.desktop": true, "imv.desktop": true, "imv-dir.desktop": true,
        "org.gnome.evince.desktop": true, "org.gnome.papers.desktop": true,
        "org.kde.okular.desktop": true, "org.pwmt.zathura.desktop": true,
        "org.gnome.totem.desktop": true, "org.gnome.showtime.desktop": true
    })
    readonly property var tacitDesktopIds: ({
        "quiet-files.desktop": true, "viewer.desktop": true, "graphis-file.desktop": true,
        "code.desktop": true, "thyris.desktop": true, "activity.desktop": true,
        "settings.desktop": true, "store.desktop": true, "help.desktop": true, "claude-app.desktop": true
    })
    readonly property var extToMime: ({
        "png": "image/png", "jpg": "image/jpeg", "jpeg": "image/jpeg", "webp": "image/webp",
        "gif": "image/gif", "bmp": "image/bmp", "svg": "image/svg+xml", "avif": "image/avif",
        "heic": "image/heic", "heif": "image/heif", "tiff": "image/tiff", "tif": "image/tiff", "ico": "image/x-icon",
        "mp4": "video/mp4", "mkv": "video/x-matroska", "webm": "video/webm", "mov": "video/quicktime",
        "avi": "video/x-msvideo", "m4v": "video/x-m4v",
        "mp3": "audio/mpeg", "flac": "audio/flac", "ogg": "audio/ogg", "opus": "audio/opus",
        "wav": "audio/wav", "m4a": "audio/x-m4a", "aac": "audio/aac",
        "pdf": "application/pdf",
        "txt": "text/plain", "md": "text/markdown", "json": "application/json",
        "py": "text/x-python", "sh": "text/x-shellscript", "qml": "text/x-qml",
        "js": "application/javascript", "c": "text/x-csrc", "cpp": "text/x-c++src",
        "h": "text/x-chdr", "java": "text/x-java", "lua": "text/x-lua",
        "css": "text/css", "html": "text/html", "htm": "text/html", "xml": "application/xml", "yaml": "application/x-yaml",
        "yml": "application/x-yaml", "toml": "application/toml", "diff": "text/x-diff", "patch": "text/x-patch",
        "zip": "application/zip", "tar": "application/x-tar",
        "tgz": "application/x-compressed-tar", "tbz": "application/x-bzip-compressed-tar",
        "tbz2": "application/x-bzip2-compressed-tar", "txz": "application/x-xz-compressed-tar",
        "tzst": "application/x-zstd-compressed-tar", "tlz": "application/x-lzip-compressed-tar",
        "gz": "application/gzip", "xz": "application/x-xz", "zst": "application/zstd",
        "bz2": "application/x-bzip2", "bz": "application/x-bzip",
        "lz": "application/x-lzip", "lzma": "application/x-lzma", "lz4": "application/x-lz4",
        "7z": "application/x-7z-compressed", "rar": "application/vnd.rar",
        "iso": "application/x-iso9660-image", "cab": "application/vnd.ms-cab-compressed",
        "cpio": "application/x-cpio", "deb": "application/vnd.debian.binary-package",
        "rpm": "application/x-rpm", "xar": "application/x-xar", "lha": "application/x-lha", "lzh": "application/x-lha"
    })
    property var userMimeDefaults: ({})
    FileView {
        id: userMimeApps
        path: `${FileUtils.trimFileProtocol(Directories.config)}/mimeapps.list`
        watchChanges: true
        printErrors: false
        onLoaded: root.parseUserMimeDefaults(text())
        onFileChanged: reload()
    }
    function parseUserMimeDefaults(raw) {
        const out = {};
        let inDefaults = false;
        for (const line of String(raw ?? "").split("\n")) {
            const t = line.trim();
            if (!t || t.startsWith("#")) continue;
            if (t.startsWith("[")) { inDefaults = (t === "[Default Applications]"); continue; }
            if (!inDefaults) continue;
            const eq = t.indexOf("=");
            if (eq <= 0) continue;
            const mime = t.slice(0, eq).trim().toLowerCase();
            const first = t.slice(eq + 1).split(";").map(s => s.trim()).find(s => s.length > 0) ?? "";
            if (mime && first && !(mime in out)) out[mime] = first;
        }
        root.userMimeDefaults = out;
    }
    function hasCustomUserHandler(path, kind) {
        let mime = "";
        if (kind === "folder") {
            mime = "inode/directory";
        } else {
            const base = (path ?? "").split("/").pop();
            const low = base.toLowerCase();
            if (low.endsWith(".tar.gz")) mime = "application/x-compressed-tar";
            else if (low.endsWith(".tar.zst")) mime = "application/x-zstd-compressed-tar";
            else if (low.endsWith(".tar.bz2")) mime = "application/x-bzip2-compressed-tar";
            else if (low.endsWith(".tar.xz")) mime = "application/x-xz-compressed-tar";
            else if (low.endsWith(".tar.lz")) mime = "application/x-lzip-compressed-tar";
            else if (low.endsWith(".tar.lzma")) mime = "application/x-lzma-compressed-tar";
            else if (low.endsWith(".tar.7z")) mime = "application/x-7z-compressed-tar";
            else {
                const dot = base.lastIndexOf(".");
                const ext = dot > 0 ? base.slice(dot + 1).toLowerCase() : "";
                mime = root.extToMime[ext] ?? "";
            }
        }
        if (!mime) return false;
        const chosen = (root.userMimeDefaults[mime] ?? "").toLowerCase();
        if (!chosen) return false;
        if (root.tacitDesktopIds[chosen] || root.suppressedDesktopIds[chosen]) return false;
        return true;
    }
    function openFile(path) {
        const p = path ?? "";
        if (!p.length) return;
        const kind = root.kindOf(p);
        if (!root.hasCustomUserHandler(p, kind)) {
            if (kind === "folder") {
                Files.open(p.replace(/\/+$/, "") || "/", "");
                return;
            }
            if (kind === "image" || kind === "video" || kind === "audio" || kind === "pdf") {
                Quickshell.execDetached([`${Directories.tacitBin}/viewer-open`, p]);
                return;
            }
            if ((kind === "code" || kind === "text") && !/\.html?$/i.test(p)) {
                root.openInCode(p, false);
                return;
            }
            if (kind === "archive") {
                Files.reveal(p);
                return;
            }
        }
        if (openProc.running) {   // a second open while one is in flight: nothing to watch it with
            Quickshell.execDetached(["xdg-open", p]);
            return;
        }
        openProc.path = p;
        openProc.running = true;
    }
    function extract(path) {
        const p = path ?? "";
        if (p.length > 0)
            Jobs.start("extract", [p]);
    }
    Process {
        id: openProc
        property string path: ""
        command: ["xdg-open", openProc.path]
        stderr: StdioCollector { id: openErr }
        onExited: code => {
            if (code === 0)
                return;
            const name = openProc.path.split("/").pop();
            const e = openErr.text.toLowerCase();
            root.openFailed(openProc.path, code === 2 ? `${name} is gone`
                : /permission denied|not permitted/.test(e) ? `No permission to open ${name}`
                : `Nothing here opens ${name}`);
        }
    }
    function reveal(path) {
        Files.reveal(path);
    }
    function openInCode(path, asProject) {
        Quickshell.execDetached(asProject ? [`${Directories.tacitBin}/code-open`, path.replace(/\/$/, "")]
            : [`${Directories.tacitBin}/code-file`, path, "0"]);
    }
    function hand(path) {
        // Everyday files (PDFs, images, docs, sheets, archives, etc.) attach cleanly in Assistant
        // without firing a hardcoded coding-terminal prompt. Code files and folders go through
        // smart git-vs-content routing in claude.qml so git repos open in Projects and everyday
        // folders open in Assistant.
        const rawList = Array.isArray(path) ? path : [path];
        const home = FileUtils.trimFileProtocol(Directories.home);
        const paths = rawList
            .map(p => String(p ?? "").trim())
            .map(p => p.startsWith("file://") ? decodeURIComponent(p.slice(7)) : p)
            .filter(p => p.length > 0);
        if (paths.length === 0) return;
        const first = paths[0];
        const kind = root.kindOf(first);
        const dir = kind === "folder"
            ? (first.replace(/\/+$/, "") || home)
            : (first.replace(/\/[^/]*$/, "") || home);
        if (paths.length === 1 && kind === "folder") {
            Claude.hand("new", dir, "");
        } else if (paths.length === 1 && kind === "code") {
            Claude.hand("attach", first);
        } else {
            Claude.hand("assistantAttach", JSON.stringify(paths), dir);
        }
        const label = paths.length === 1
            ? `Handed to Praxis · ${first.replace(/\/+$/, "").split("/").pop()}`
            : `Handed ${paths.length} files to Praxis`;
        IslandController.request("copied", { "icon": "smart_toy", "text": label }, 70);
    }
    function toPhone(path) {
        PhoneLink.send([path]);
    }
    function copyPath(path) {
        Quickshell.execDetached(["bash", "-c", `printf '%s' '${StringUtils.shellSingleQuoteEscape(path)}' | wl-copy`]);
    }
}
