import QtQuick
import qs.Common
import qs.DCommon.Widgets as DCommon
import qs.Widgets

Rectangle {
    id: cmdRow

    required property var settings
    required property string label
    required property string command

    width: parent ? parent.width : 400
    implicitHeight: cmdInnerRow.implicitHeight + Theme.spacingS * 2
    radius: Theme.cornerRadius
    color: Theme.surfaceContainerHigh
    border.width: 1
    border.color: Theme.outlineMedium

    Row {
        id: cmdInnerRow
        anchors.left: parent.left
        anchors.right: parent.right
        anchors.top: parent.top
        anchors.margins: Theme.spacingS
        spacing: Theme.spacingS

        Column {
            width: Math.max(80, parent.width - copyCmdBtn.width - Theme.spacingS)
            spacing: 2

            StyledText {
                width: parent.width
                text: cmdRow.label
                font.pixelSize: Theme.fontSizeSmall - 1
                font.weight: Font.Medium
                color: Theme.surfaceVariantText
            }

            StyledText {
                width: parent.width
                text: cmdRow.command
                font.family: "monospace"
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceText
                wrapMode: Text.WrapAnywhere
            }
        }

        DCommon.DActionButton {
            id: copyCmdBtn
            anchors.verticalCenter: parent.verticalCenter
            iconName: "content_copy"
            tooltipText: "Copy command"
            onClicked: cmdRow.settings.copyToClipboard(cmdRow.command, cmdRow.label)
        }
    }
}