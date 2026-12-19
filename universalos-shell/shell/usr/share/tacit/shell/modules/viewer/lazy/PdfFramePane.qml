import QtQuick
import QtQuick.Pdf
import QtQuick.Shapes
import qs.modules.common
import ".."

// Lazy-loaded PDF card & highlight layer (only instantiated for PDF entries).
Item {
    id: pane
    property var fr: null

    Rectangle {
        anchors.fill: parent
        color: pane.fr && pane.fr.locked ? Qt.rgba(1, 1, 1, 0.06) : Qt.rgba(0.984, 0.980, 0.973, 1.0)
    }
    PdfPageImage {
        anchors.fill: parent
        document: pane.fr ? pane.fr.pdfDoc : null
        currentFrame: pane.fr && pane.fr.isLanded ? Math.min(pane.fr.v.pdfPage, Math.max(0, (pane.fr.pdfDoc?.pageCount ?? 1) - 1)) : 0
        asynchronous: true
        fillMode: Image.PreserveAspectFit
        sourceSize.width: 1000
        sourceSize.height: 0
    }
    Shape {
        id: hitShape
        anchors.fill: parent
        visible: pane.fr !== null && pane.fr.isLanded && pane.fr.v.query.length > 0 && pane.fr.v.reader !== null
        readonly property real k: pane.fr && pane.fr.pdfReady ? width / pane.fr.pdfDoc.pagePointSize(pane.fr.v.pdfPage).width : 1
        ShapePath {
            strokeWidth: -1
            fillColor: Qt.rgba(Appearance.m3colors.m3primary.r, Appearance.m3colors.m3primary.g, Appearance.m3colors.m3primary.b, 0.55)
            scale: Qt.size(hitShape.k, hitShape.k)
            PathMultiline {
                id: pageHits
                function refresh() { paths = pane.fr && pane.fr.v.reader ? pane.fr.v.reader.polysOn(pane.fr.v.pdfPage) : []; }
                property var follow: Connections {
                    target: pane.fr ? pane.fr.v : null
                    function onPdfPageChanged() { pageHits.refresh(); }
                    function onReaderChanged() { pageHits.refresh(); }
                }
                property var follow2: Connections {
                    target: pane.fr && pane.fr.v ? pane.fr.v.reader : null
                    ignoreUnknownSignals: true
                    function onStampChanged() { pageHits.refresh(); }
                }
            }
        }
        ShapePath {
            strokeWidth: 1.5
            strokeColor: Appearance.m3colors.m3primaryContainer
            fillColor: Qt.rgba(Appearance.m3colors.m3primary.r, Appearance.m3colors.m3primary.g, Appearance.m3colors.m3primary.b, 0.9)
            scale: Qt.size(hitShape.k, hitShape.k)
            PathMultiline {
                paths: pane.fr && pane.fr.v.reader && pane.fr.v.reader.search.currentResult >= 0 && pane.fr.v.reader.search.currentPage === pane.fr.v.pdfPage
                    ? pane.fr.v.reader.search.currentResultBoundingPolygons : []
            }
        }
    }
    Image {
        anchors.fill: parent
        visible: !(pane.fr && pane.fr.pdfReady)
        source: pane.fr && pane.fr.e ? (pane.fr.v.fallbackPages(pane.fr.e.path)[0] ?? "") : ""
        asynchronous: true
        fillMode: Image.PreserveAspectFit
        smooth: true
    }
    VT {
        visible: pane.fr !== null && pane.fr.locked && !pane.fr.isLanded
        anchors.centerIn: parent
        ink: 2
        text: "Locked"
    }
}
