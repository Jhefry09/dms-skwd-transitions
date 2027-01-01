import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommon

// Compact category navigation. The rail collapses to icons before the
// settings content becomes cramped.
Item {
    id: rail

    required property var view

    readonly property int rowHeight: 44

    width: view.compact ? 48 : 172
    implicitHeight: categoryColumn.implicitHeight
    height: implicitHeight

    Accessible.role: Accessible.PageTabList
    Accessible.name: "Settings sections"

    Column {
        id: categoryColumn
        width: parent.width

        Repeater {
            model: rail.view.categories

            delegate: Rectangle {
                id: entry

                required property var modelData
                readonly property bool selected: rail.view.current === modelData.id

                width: rail.width
                height: rail.rowHeight
                radius: Theme.cornerRadius
                color: selected
                    ? Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.16)
                    : "transparent"
                border.width: activeFocus ? 1 : 0
                border.color: Theme.primary

                activeFocusOnTab: true
                Accessible.role: Accessible.PageTab
                Accessible.name: modelData.name
                Accessible.checkable: true
                Accessible.checked: selected
                Accessible.onPressAction: rail.view.pick(modelData.id)

                Keys.onPressed: event => {
                    if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                            || event.key === Qt.Key_Space) {
                        rail.view.pick(modelData.id);
                        event.accepted = true;
                    }
                }

                Row {
                    anchors.fill: parent
                    anchors.leftMargin: rail.view.compact ? 12 : Theme.spacingM
                    anchors.rightMargin: Theme.spacingS
                    spacing: Theme.spacingS

                    DCommon.DIcon {
                        anchors.verticalCenter: parent.verticalCenter
                        name: entry.modelData.icon
                        size: 20
                        color: entry.selected ? Theme.primary : Theme.surfaceVariantText
                    }

                    StyledText {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !rail.view.compact
                        width: parent.width - 20 - Theme.spacingS
                        text: entry.modelData.name
                        font.pixelSize: Theme.fontSizeSmall
                        font.weight: entry.selected ? Font.Medium : Font.Normal
                        color: entry.selected ? Theme.surfaceText : Theme.surfaceVariantText
                        elide: Text.ElideRight
                    }
                }

                TapHandler {
                    onTapped: {
                        entry.forceActiveFocus();
                        rail.view.pick(entry.modelData.id);
                    }
                }

                HoverHandler {
                    cursorShape: Qt.PointingHandCursor
                }
            }
        }
    }
}