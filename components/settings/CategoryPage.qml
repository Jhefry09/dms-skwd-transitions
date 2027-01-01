import QtQuick
import qs.Common
import qs.Widgets
import qs.DCommon.Widgets as DCommon

// One category of settings. Normal and Advanced children stay in the visual
// parent chain so DMS setting widgets can find PluginSettings through
// QmlUtils.findSettings().
Item {
    id: page

    required property var view
    required property string category
    required property var settings

    default property alias content: body.data
    property alias advanced: advancedBody.data
    property bool advancedOpen: false

    readonly property var info: view.info(category)

    visible: view.filtering
        ? (view.counts[category] || 0) > 0
        : view.current === category
    width: parent ? parent.width : 0
    implicitHeight: layout.implicitHeight

    function shown(key) {
        return !view.filtering || view.hits[String(key)] === true;
    }

    function collectSearchEntries() {
        const found = [];
        function walk(item, sectionName) {
            if (!item)
                return;
            let nextSection = sectionName;
            if (item !== page && typeof item.title === "string" && item.title !== "")
                nextSection = item.title;
            if (item.settingKey !== undefined && item.label !== undefined) {
                found.push({
                    id: String(item.settingKey),
                    category: page.category,
                    label: String(item.label),
                    help: String(item.description || ""),
                    keywords: nextSection
                });
            }
            const children = item.children || [];
            for (let i = 0; i < children.length; i++)
                walk(children[i], nextSection);
        }
        walk(page, "");
        return found;
    }

    Component.onCompleted: view.registerPage(page)

    Connections {
        target: view
        function onFilteringChanged() {
            if (view.filtering)
                page.advancedOpen = true;
        }
    }

    Column {
        id: layout
        width: parent.width
        spacing: Theme.spacingM

        Row {
            width: parent.width
            height: 28
            spacing: Theme.spacingS

            DCommon.DIcon {
                anchors.verticalCenter: parent.verticalCenter
                name: page.info.icon
                size: 20
                color: Theme.primary
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                text: page.info.name
                font.pixelSize: Theme.fontSizeLarge
                font.weight: Font.Bold
                color: Theme.surfaceText
            }

            StyledText {
                anchors.verticalCenter: parent.verticalCenter
                visible: !page.view.compact
                width: parent.width - x
                text: "· " + page.info.help
                font.pixelSize: Theme.fontSizeSmall
                color: Theme.surfaceVariantText
                elide: Text.ElideRight
            }
        }

        Column {
            id: body
            width: parent.width
            spacing: Theme.spacingM
        }

        Item {
            id: advancedFold
            visible: advancedBody.children.length > 0
            width: advancedRow.width
            height: 28
            activeFocusOnTab: visible

            Accessible.role: Accessible.Button
            Accessible.name: "Advanced"
            Accessible.checkable: true
            Accessible.checked: page.advancedOpen
            Accessible.onPressAction: page.advancedOpen = !page.advancedOpen

            Keys.onPressed: event => {
                if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter
                        || event.key === Qt.Key_Space) {
                    page.advancedOpen = !page.advancedOpen;
                    event.accepted = true;
                }
            }

            Row {
                id: advancedRow
                height: parent.height
                spacing: Theme.spacingXS

                DCommon.DIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    name: page.advancedOpen ? "expand_less" : "expand_more"
                    size: 18
                    color: Theme.surfaceVariantText
                }

                StyledText {
                    anchors.verticalCenter: parent.verticalCenter
                    text: "Advanced"
                    font.pixelSize: Theme.fontSizeSmall
                    color: Theme.surfaceVariantText
                }
            }

            TapHandler {
                onTapped: {
                    advancedFold.forceActiveFocus();
                    page.advancedOpen = !page.advancedOpen;
                }
            }

            HoverHandler {
                cursorShape: Qt.PointingHandCursor
            }
        }

        Item {
            width: parent.width
            height: page.advancedOpen ? advancedBody.implicitHeight : 0
            visible: advancedBody.children.length > 0

            Column {
                id: advancedBody
                width: parent.width
                spacing: Theme.spacingM
                visible: page.advancedOpen
            }
        }
    }
}