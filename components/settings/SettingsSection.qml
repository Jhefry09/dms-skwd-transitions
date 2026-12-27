import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommon

// Reusable card for a cohesive group of settings. Collapsed content keeps its
// state but does not occupy layout space.
Rectangle {
    id: section

    property string iconName: ""
    property string title: ""
    property string subtitle: ""
    property bool expanded: false
    readonly property bool isSettingsSection: true
    default property alias content: contentColumn.data

    width: parent ? parent.width : 0
    implicitHeight: layout.implicitHeight + Theme.spacingM * 2
    radius: Theme.cornerRadius
    color: Theme.cardSurface
    border.width: 1
    border.color: Theme.outlineMedium

    Column {
        id: layout
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.spacingM
        spacing: Theme.spacingS

        Item {
            id: header
            width: parent.width
            height: Math.max(headerText.implicitHeight, 28)
            activeFocusOnTab: true

            Accessible.role: Accessible.Button
            Accessible.name: section.title
            Accessible.checkable: true
            Accessible.checked: section.expanded
            Accessible.onPressAction: section.expanded = !section.expanded

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                        || event.key === Qt.Key_Space) {
                    section.expanded = !section.expanded;
                    event.accepted = true;
                }
            }

            Row {
                anchors.fill: parent
                spacing: Theme.spacingS

                DCommon.DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: section.iconName !== ""
                    name: section.iconName
                    size: 20
                    color: Theme.primary
                }

                Column {
                    id: headerText
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - (section.iconName !== "" ? 20 + Theme.spacingS : 0)
                        - 18 - Theme.spacingS
                    spacing: 2

                    StyledText {
                        width: parent.width
                        text: section.title
                        font.pixelSize: Theme.fontSizeMedium
                        font.weight: Font.Bold
                        color: Theme.surfaceText
                        wrapMode: Text.WordWrap
                    }

                    StyledText {
                        visible: section.subtitle !== ""
                        width: parent.width
                        text: section.subtitle
                        font.pixelSize: Theme.fontSizeSmall
                        color: Theme.surfaceVariantText
                        wrapMode: Text.WordWrap
                    }
                }

                DCommon.DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: section.expanded ? "expand_less" : "expand_more"
                    size: 18
                    color: Theme.surfaceVariantText
                }
            }

            TapHandler {
                onTapped: {
                    header.forceActiveFocus();
                    section.expanded = !section.expanded;
                }
            }

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
        }

        Rectangle {
            width: parent.width
            height: 1
            visible: section.expanded
            color: Theme.outlineMedium
            opacity: 0.4
        }

        Item {
            width: parent.width
            height: section.expanded ? contentColumn.implicitHeight : 0
            visible: section.expanded

            Column {
                id: contentColumn
                width: parent.width
                spacing: Theme.spacingM
                visible: section.expanded
            }
        }
    }
}