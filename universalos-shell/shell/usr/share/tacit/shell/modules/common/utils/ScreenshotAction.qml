pragma ComponentBehavior: Bound
pragma Singleton
import qs.modules.common
import qs.modules.common.utils
import qs.modules.common.functions
import qs.modules.common.widgets
import qs.services
import QtQuick
import QtQuick.Controls
import Qt.labs.synchronizer
import Quickshell

Singleton {
    id: root

    enum Action {
        Copy,
        Edit,
        Search,
        CharRecognition,
        Record,
        RecordWithSound,
        Claude
    }

    property string imageSearchEngineBaseUrl: Config.options.search.imageSearch.imageSearchEngineBaseUrl
    property string fileUploadApiEndpoint: "https://uguu.se/upload"

    function getCommand(x, y, width, height, screenshotPath, action, saveDir = "") {
        // Set command for action
        const rx = Math.round(x);
        const ry = Math.round(y);
        const rw = Math.round(width);
        const rh = Math.round(height);
        if (rw <= 0 || rh <= 0) {
            // ImageMagick reads a 0x0 crop geometry as "everything left", i.e. the whole screen
            console.warn("[Screenshot] Refusing a zero-size crop.");
            return null;
        }
        const cropBase = `magick '${StringUtils.shellSingleQuoteEscape(screenshotPath)}' `
            + `-crop ${rw}x${rh}+${rx}+${ry} +repage`
        const cropToStdout = `${cropBase} -`
        const cropInPlace = `${cropBase} '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
        const cleanup = `rm '${StringUtils.shellSingleQuoteEscape(screenshotPath)}'`
        const slurpRegion = `${rx},${ry} ${rw}x${rh}`
        const uploadAndGetUrl = (filePath) => {
            return `curl -sF files[]=@'${StringUtils.shellSingleQuoteEscape(filePath)}' ${root.fileUploadApiEndpoint} | jq -r '.files[0].url'`
        }
        const qsPath = StringUtils.shellSingleQuoteEscape(Quickshell.shellPath(""));
        const notchCopied = (msg) => `(qs -p '${qsPath}' ipc call island copied '${StringUtils.shellSingleQuoteEscape(msg)}' >/dev/null 2>&1 || notify-send "${msg}" "Copied to clipboard" -a "Screen Snip" -i "image-x-generic")`;
        const notchShot = (pathExpr) => `(qs -p '${qsPath}' ipc call island screenshotSaved ${pathExpr} >/dev/null 2>&1 || ${notchCopied(Translation.tr("Screenshot copied"))})`;
        // Annotator if installed; otherwise save and open in Tacit Viewer ("Tacit opens itself")
        const annotationTool = Config.options.regionSelector.annotation.useSatty ? "satty" : "swappy";
        const viewerOpen = StringUtils.shellSingleQuoteEscape(`${Directories.tacitBin}/viewer-open`);
        const _rawSave = String(saveDir ?? "").trim();
        const resolvedSaveDir = _rawSave === "~" ? Quickshell.env("HOME") : (_rawSave.startsWith("~/") ? `${Quickshell.env("HOME")}${_rawSave.slice(1)}` : _rawSave);
        const fallbackDir = resolvedSaveDir !== "" ? resolvedSaveDir : `${FileUtils.trimFileProtocol(Directories.pictures)}/Screenshots`;
        const fallbackDirQ = StringUtils.shellSingleQuoteEscape(fallbackDir);
        const annotationCommand = `if command -v ${annotationTool} > /dev/null; then ${annotationTool} -f -; `
            + `else mkdir -p '${fallbackDirQ}' && fBase='${fallbackDirQ}'"/screenshot-$(date '+%Y-%m-%d_%H.%M.%S')" && f="$fBase.png" && `
            + `suffix=1 && while [ -e "$f" ]; do f="$fBase-$suffix.png"; suffix=$((suffix+1)); done && `
            + `cat > "$f" && wl-copy < "$f" && ([ -x '${viewerOpen}' ] && '${viewerOpen}' "$f" || xdg-open "$f"); fi`;
        switch (action) {
            case ScreenshotAction.Action.Copy:
                if (resolvedSaveDir === "") {
                    // Clipboard-only mode: keep a private temp preview so the Stratum Screenshot Notch
                    // still renders the live draggable thumbnail + Ask / Edit controls.
                    const tmpDirQ = StringUtils.shellSingleQuoteEscape(Directories.screenshotTemp);
                    return ["bash", "-c", `umask 077 && mkdir -p '${tmpDirQ}' && find '${tmpDirQ}' -maxdepth 1 -name 'clip-*.png' -mmin +60 -delete; `
                        + `clipPath='${tmpDirQ}'"/clip-$(date '+%s%N').png" && ${cropInPlace} && mv '${StringUtils.shellSingleQuoteEscape(screenshotPath)}' "$clipPath" && `
                        + `wl-copy < "$clipPath" && ${notchShot('"$clipPath"')}`]
                    break;
                }
                return [
                    "bash", "-c",
                    `mkdir -p '${StringUtils.shellSingleQuoteEscape(resolvedSaveDir)}' && \
                    savePathBase='${StringUtils.shellSingleQuoteEscape(resolvedSaveDir)}'"/screenshot-$(date '+%Y-%m-%d_%H.%M.%S')" && \
                    savePath="$savePathBase.png" && \
                    suffix=1 && while [ -e "$savePath" ]; do savePath="$savePathBase-$suffix.png"; suffix=$((suffix+1)); done && \
                    ${cropInPlace} && cp '${StringUtils.shellSingleQuoteEscape(screenshotPath)}' "$savePath" && \
                    wl-copy < "$savePath" && \
                    ${cleanup} && \
                    ${notchShot('"$savePath"')}`
                ]

                break;
            case ScreenshotAction.Action.Edit:
                return ["bash", "-c", `${cropToStdout} | ${annotationCommand}; ${cleanup}`]
                break;
            case ScreenshotAction.Action.Search:
                // Offline or with the host down the upload prints nothing (or "null"): the search must not open on an
                // empty address, so it opens only on a real one and says so when there is none
                const failed = Translation.tr("Could not upload the picture"), failedBody = Translation.tr("No search was opened");
                return ["bash", "-c", `${cropInPlace} && { url=$(${uploadAndGetUrl(screenshotPath)}); `
                    + `if [ -n "$url" ] && [ "$url" != null ]; then xdg-open "${root.imageSearchEngineBaseUrl}$url"; `
                    + `else notify-send "${failed}" "${failedBody}" -a "Screen Snip" -i "image-x-generic"; fi; ${cleanup}; }`]
                break;
            case ScreenshotAction.Action.CharRecognition: {
                // wl-copy with nothing to read empties the clipboard, so a region without text must not reach it
                const shot = StringUtils.shellSingleQuoteEscape(screenshotPath);
                const copied = Translation.tr("Text copied"), copiedBody = Translation.tr("Copied to the clipboard");
                const none = Translation.tr("No text found"), noneBody = Translation.tr("Nothing was copied");
                const missing = Translation.tr("Text recognition not installed"), missingBody = Translation.tr("Install tesseract to copy text from the screen");
                return ["bash", "-c",
                    `if ! command -v tesseract >/dev/null 2>&1; then `
                    + `(qs -p '${qsPath}' ipc call island note error '${StringUtils.shellSingleQuoteEscape(missing)}' >/dev/null 2>&1 || notify-send "${missing}" "${missingBody}" -a "Screen Snip" -i "image-x-generic"); `
                    + `${cleanup}; exit 1; fi; `
                    + `${cropInPlace} && langs=$(tesseract --list-langs 2>/dev/null | awk 'NR>1 && $1 != "osd" {print $1}' | paste -sd+ -) && `
                    + `text=$(if [ -n "$langs" ]; then tesseract '${shot}' stdout -l "$langs" 2>/dev/null; else tesseract '${shot}' stdout 2>/dev/null; fi); `
                    + `if [ -n "$(printf %s "$text" | tr -d '[:space:]')" ]; then printf %s "$text" | wl-copy && ${notchCopied(copied)}; `
                    + `else (qs -p '${qsPath}' ipc call island note text_fields '${StringUtils.shellSingleQuoteEscape(none)}' >/dev/null 2>&1 || notify-send "${none}" "${noneBody}" -a "Screen Snip" -i "image-x-generic"); fi; ${cleanup}`]
            }
            case ScreenshotAction.Action.Record:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${slurpRegion}'`]
                break;
            case ScreenshotAction.Action.RecordWithSound:
                return ["bash", "-c", `${Directories.recordScriptPath} --region '${slurpRegion}' --sound`]
                break;
            case ScreenshotAction.Action.Claude:
                // the crop goes to the notch's Ask (IslandAsk), attached to the question you are writing
                // The crop stays on disk after the ask: ${cleanup} removes the full-screen source, not
                // this file, and nothing else prunes the directory - it grew for the life of the
                // install. A capture is handed over within seconds, so anything a day old is dead;
                // the sweep is by directory, so it bounds the window shots written beside it too.
                return ["bash", "-c", `d='${StringUtils.shellSingleQuoteEscape(Directories.agentHostRegion)}' && mkdir -p "$d" && find "$d" -maxdepth 1 -type f -mtime +1 -delete; f="$d/region-$(date '+%Y-%m-%d_%H.%M.%S')-$$.png" && ${cropToStdout} > "$f" && ${cleanup} && qs -p '${StringUtils.shellSingleQuoteEscape(Quickshell.shellPath(""))}' ipc call island askWith "$f"`]
                break;
            default:
                console.warn("[Region Selector] Unknown snip action, skipping snip.");
                return;
        }
    }
}
