import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommon

// Search box shared by all settings pages. The view owns the query so a
// page can clear it without breaking the field's text synchronization.
Rectangle {
    id: field

    required property var view

    signal released

    function focusField() {
        input.forceActiveFocus();
        input.selectAll();
    }

    readonly property bool typed: view.query !== ""

    height: 44
    radius: height / 2
    color: Theme.surfaceContainerHigh
    border.width: typed || input.activeFocus ? 2 : 1
    border.color: typed || input.activeFocus ? Theme.primary : Theme.outlineMedium

    DCommon.DIcon {
        id: glass
        anchors.left: parent.left
        anchors.leftMargin: 12
        anchors.verticalCenter: parent.verticalCenter
        name: "search"
        size: 20
        color: field.typed ? Theme.primary : Theme.surfaceVariantText
    }

    TextInput {
        id: input
        anchors.left: glass.right
        anchors.leftMargin: Theme.spacingS
        anchors.right: hint.left
        anchors.rightMargin: Theme.spacingS
        anchors.verticalCenter: parent.verticalCenter
        clip: true
        font.pixelSize: Theme.fontSizeMedium
        color: Theme.surfaceText
        selectionColor: Theme.primary
        selectedTextColor: Theme.primaryText
        maximumLength: 80
        Accessible.role: Accessible.EditableText
        Accessible.name: "Search settings"
        onTextChanged: field.view.query = text
        onAccepted: field.view.openFirst()
        Keys.onEscapePressed: {
            if (text !== "")
                text = "";
            else
                field.released();
        }

        Connections {
            target: field.view
            function onQueryChanged() {
                if (input.text !== field.view.query)
                    input.text = field.view.query;
            }
        }

        StyledText {
            anchors.verticalCenter: parent.verticalCenter
            visible: input.text === "" && !input.preeditText
            text: "Search settings"
            font.pixelSize: Theme.fontSizeMedium
            color: Theme.surfaceVariantText
        }
    }

    Rectangle {
        id: hint
        anchors.right: parent.right
        anchors.rightMargin: 8
        anchors.verticalCenter: parent.verticalCenter
        width: hintText.implicitWidth + 16
        height: 24
        radius: 12
        color: Qt.rgba(Theme.surfaceText.r, Theme.surfaceText.g, Theme.surfaceText.b, 0.07)

        StyledText {
            id: hintText
            anchors.centerIn: parent
            text: field.typed ? "Esc clears" : field.view.compact ? "/" : "Ctrl+F or /"
            font.pixelSize: Theme.fontSizeSmall
            color: Theme.surfaceVariantText
        }
    }
}