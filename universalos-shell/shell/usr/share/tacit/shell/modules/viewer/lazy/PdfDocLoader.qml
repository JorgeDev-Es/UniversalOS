import QtQuick
import QtQuick.Pdf

// Lazy-loaded PdfDocument wrapper (QtQuick.Pdf / PDFium is never loaded for non-PDF files).
QtObject {
    id: wrap
    property var fr: null
    readonly property var doc: d
    readonly property bool ready: d.status === PdfDocument.Ready
    readonly property bool errored: d.status === PdfDocument.Error

    property PdfDocument d: PdfDocument {
        source: wrap.fr ? wrap.fr.url : ""
        onPasswordRequired: if (wrap.fr) wrap.fr.locked = true
        onStatusChanged: {
            if (!wrap.fr || !wrap.fr.e) return;
            if (d.status === PdfDocument.Ready) {
                wrap.fr.locked = false;
                wrap.fr.v.setAspectOf(wrap.fr.e.path, d.pagePointSize(0).width / d.pagePointSize(0).height);
            } else if (d.status === PdfDocument.Error && !wrap.fr.locked) {
                wrap.fr.v.needFallback(wrap.fr.e.path);
            }
        }
    }
}
