import QtQuick
import QtQuick.Layouts
import qs.modules.stratum as S

// Stratum soft inset hairline divider.
Rectangle {
    Layout.fillWidth: true
    Layout.topMargin: 2
    Layout.bottomMargin: 2
    implicitHeight: 1
    color: S.DS.hairlineSoft
}
