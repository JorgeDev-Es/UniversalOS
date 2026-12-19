import QtQuick
import QtQuick.Controls
import QtQuick.Layouts
import Quickshell
import Quickshell.Io
import Quickshell.Widgets
import qs.services
import qs.modules.common
import qs.modules.common.functions
import qs.modules.common.primitives
import qs.modules.tacit
import qs.modules.stratum as S
// factory-allow: legacy-widget-regression — modules/settings/* primitives are migrated to Stratum
import ".."

Item {
    id: accountPage
    property var root
    property var pageScroll
    property var pageColumn
    property var faceCopy
    implicitHeight: acct.implicitHeight

    Component.onCompleted: accountPage.takeAnchor(root?.pageAnchor ?? "")
    Connections {
        target: accountPage.root
        function onAnchorAsked(anchor) { accountPage.takeAnchor(anchor); }
    }
    function takeAnchor(anchor) {
        if (anchor === "password") {
            root.pageAnchor = "";
            passwordRow.said = "";
            passwordRow.asking = true;
            Qt.callLater(() => nowField.focusInput());
        }
    }

    ColumnLayout {
        id: acct
        anchors.left: parent.left
        anchors.right: parent.right
        spacing: 0
        // ~/.face is the picture login screens and apps read for the account; the shell's own
        // widgets read profile.avatarPath, so both point at it.
        readonly property string facePath: `${Quickshell.env("HOME")}/.face`

        Group {
            RowLayout {
                Layout.fillWidth: true
                Layout.topMargin: 16
                Layout.bottomMargin: 16
                Layout.leftMargin: 0
                Layout.rightMargin: 0
                spacing: 16
                ClippingRectangle {
                    id: faceTile
                    implicitWidth: 64
                    implicitHeight: 64
                    radius: 32
                    color: ColorUtils.transparentize(Appearance.m3colors.m3onSurface, 0.9)
                    S.TGlyph {
                        anchors.centerIn: parent
                        visible: face.status !== Image.Ready
                        text: "person"
                        size: 32
                        ink: "meta"
                    }
                    Image {
                        id: face
                        anchors.fill: parent
                        fillMode: Image.PreserveAspectCrop
                        // the query changes the url, so a new picture over the same file is read again
                        source: `file://${acct.facePath}?${root.faceVersion}`
                        cache: false
                        asynchronous: true
                    }
                }
                ColumnLayout {
                    spacing: 2
                    S.TText {
                        text: Config.options.profile.displayName || Config.options.island.greeting.name || SystemInfo.username
                        role: "pageTitle"
                        size: 22
                        wght: 540
                        ink: "main"
                    }
                    S.TText {
                        text: SystemInfo.hostname.length > 0
                            ? `${SystemInfo.username} on ${SystemInfo.hostname}`
                            : SystemInfo.username
                        role: "meta"
                        size: 14
                        ink: "meta"
                    }
                }
            }
        }
        Group {
            title: "You"
            FieldRow {
                glyph: "badge"
                label: "Your name"
                description: "The notch uses it to say hello"
                placeholder: SystemInfo.username
                text: Config.options.profile.displayName || Config.options.island.greeting.name
                // the notch says hello by the first word of it: Setup's first name was kept on its own and won
                onCommitted: value => {
                    Config.options.profile.displayName = value;
                    Config.options.island.greeting.name = value.trim().split(/\s+/)[0] ?? "";
                }
            }
            SettingRow {
                id: pictureRow
                glyph: "account_circle"
                label: "Picture"
                description: "For login screens and apps that show who is signed in"
                clickable: false
                activeFocusOnTab: false
                control: Row {
                    spacing: 6
                    S.TButton {
                        visible: face.status === Image.Ready
                        text: "Remove picture"
                        variant: "word"
                        compact: true
                        onClicked: {
                            const home = Quickshell.env("HOME");
                            faceCopy.command = ["bash", "-c", 'rm -f "$1/.face"', "_", home];
                            faceCopy.running = true;
                            Config.options.profile.avatarPath = "";
                            Config.options.profile.avatarPicture = "";
                        }
                    }
                    S.TButton {
                        text: "Choose…"
                        variant: "subtle"
                        compact: true
                        // the picture it replaces is kept once, as ~/.face.previous
                        onClicked: root.pickFile("Your picture", `${FileUtils.trimFileProtocol(Directories.pictures)}`, path => {
                            const home = Quickshell.env("HOME");
                            faceCopy.command = ["bash", "-c", '[ -e "$2/.face" ] && cp -f "$2/.face" "$2/.face.previous"; cp -f "$1" "$2/.face"', "_", path, home];
                            faceCopy.running = true;
                            Config.options.profile.avatarPath = `${home}/.face`;
                            Config.options.profile.avatarPicture = "";
                        })
                    }
                }
            }
        }
        // the one you have now and the new one twice, on a line under the row (as a Wi-Fi password is asked);
        // scripts/settings/passwd.py changes it, the passwords on its stdin
        Group {
            title: "Password"
            SettingRow {
                id: passwordRow
                property bool asking: false
                property string said: ""
                glyph: "password"
                label: "Change your password"
                description: passwdProc.running ? "Changing…"
                    : passwordRow.said.length > 0 ? passwordRow.said : "Asks for your current password, then a new one"
                onActivated: {
                    if (passwordRow.asking) {
                        nowField.text = newField.text = againField.text = "";
                        passwordRow.said = "";
                        passwordRow.asking = false;
                        return;
                    }
                    passwordRow.said = "";
                    passwordRow.asking = true;
                    nowField.focusInput();
                }
                control: S.TGlyph {
                    text: passwordRow.asking ? "expand_less" : "expand_more"
                    size: 18
                    ink: "meta"
                }
                function submit() {
                    if (passwdProc.running)
                        return;
                    if (newField.text.length === 0) {
                        passwordRow.said = "Enter a new password";
                        newField.focusInput();
                        return;
                    }
                    if (newField.text !== againField.text) {
                        passwordRow.said = "The new passwords don't match";
                        againField.text = "";
                        againField.focusInput();
                        return;
                    }
                    passwdProc.secret = `${nowField.text}\n${newField.text}\n`;
                    passwdProc.running = true;
                }
            }
            SettingRow {
                visible: passwordRow.asking
                topRule: true
                clickable: false
                // Stack the three password inputs vertically with Cancel/Change underneath so fields never overlap on 1080p or narrow windows.
                stacked: true
                label: "Current and new password"
                onVisibleChanged: if (visible) nowField.focusInput()
                control: ColumnLayout {
                    width: parent ? parent.width : 380
                    spacing: 8
                    LineField { id: nowField; Layout.fillWidth: true; secret: true; placeholder: "Current password"; onAccepted: newField.focusInput(); onCancelled: passwordCancel.clicked() }
                    LineField { id: newField; Layout.fillWidth: true; secret: true; placeholder: "New password"; onAccepted: againField.focusInput(); onCancelled: passwordCancel.clicked() }
                    LineField { id: againField; Layout.fillWidth: true; secret: true; placeholder: "Confirm password"; onAccepted: passwordRow.submit(); onCancelled: passwordCancel.clicked() }
                    RowLayout {
                        Layout.fillWidth: true
                        Layout.topMargin: 2
                        spacing: 8
                        Item { Layout.fillWidth: true }
                        S.TButton {
                            id: passwordCancel
                            variant: "subtle"
                            text: "Cancel"
                            onClicked: {
                                nowField.text = newField.text = againField.text = "";
                                passwordRow.said = "";
                                passwordRow.asking = false;
                            }
                        }
                        S.TButton {
                            variant: "primary"
                            text: "Change password"
                            enabled: nowField.text.length > 0 && newField.text.length > 0 && againField.text.length > 0
                            onClicked: passwordRow.submit()
                        }
                    }
                }
            }
            Process {
                id: passwdProc
                property string secret: ""
                stdinEnabled: true
                command: ["python3", "-I", Quickshell.shellPath("scripts/settings/passwd.py")]
                onStarted: {
                    passwdProc.write(passwdProc.secret);
                    passwdProc.secret = "";
                }
                stdout: StdioCollector {
                    onStreamFinished: {
                        const said = text.trim();
                        passwordRow.said = said === "changed" ? "Changed" : (said || "It did not change");
                        // only what was refused is typed again (passwd.py's words): the one now, a try that counts
                        // toward the lock-out like one at the lock screen, or the new one twice; all three otherwise
                        const wrongNow = said === "That is not your password now";
                        const wrongNew = said.startsWith("The new one");
                        if (!wrongNew)
                            nowField.text = "";
                        if (!wrongNow)
                            newField.text = againField.text = "";
                        if (said === "changed")
                            passwordRow.asking = false;
                        else if (wrongNew)
                            newField.focusInput();
                        else
                            nowField.focusInput();
                    }
                }
            }
        }
    }
}
