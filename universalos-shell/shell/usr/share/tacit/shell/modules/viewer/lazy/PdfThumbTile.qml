import QtQuick
import QtQuick.Pdf

// Lazy-loaded PDF thumbnail tile (only instantiated inside the PDF page strip).
PdfPageImage {
    property var vw: null
    property int pageIndex: 0
    document: vw && vw.reader ? vw.reader.doc : null
    currentFrame: pageIndex
    asynchronous: true
    fillMode: Image.PreserveAspectFit
    sourceSize.width: 128
    sourceSize.height: 0
}
