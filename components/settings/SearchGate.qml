import QtQuick
import qs.Common
import qs.Widgets

// Visibility gate used by the settings pages while a search is active.
// The wrapped control keeps its own bindings and conditional visibility.
Item {
    id: gate

    required property var view
    property var settingKeys: []
    default property alias content: contentColumn.data

    readonly property bool matches: {
        if (!view.filtering)
            return !view.revealSingle;
        for (let i = 0; i < settingKeys.length; i++) {
            if (view.hits[String(settingKeys[i])] === true)
                return true;
        }
        return false;
    }

    readonly property bool lit: {
        if (view.litKey === "")
            return false;
        for (let i = 0; i < settingKeys.length; i++) {
            if (String(settingKeys[i]) === view.litKey)
                return true;
        }
        return false;
    }

    function expandMatchedSection() {
        if ((!view.filtering && !view.revealSingle) || (!matches && !lit))
            return;
        for (let i = 0; i < contentColumn.children.length; i++) {
            const child = contentColumn.children[i];
            if (child.isSettingsSection === true)
                child.expanded = true;
        }
    }

    onMatchesChanged: expandMatchedSection()
    onLitChanged: expandMatchedSection()
    Component.onCompleted: expandMatchedSection()

    visible: matches || lit
    width: parent ? parent.width : 0
    implicitHeight: (matches || lit) ? contentColumn.implicitHeight : 0
    height: implicitHeight

    Rectangle {
        anchors.fill: parent
        visible: gate.lit
        z: -1
        radius: Theme.cornerRadius
        color: Qt.rgba(Theme.primary.r, Theme.primary.g, Theme.primary.b, 0.08)
        border.width: 1
        border.color: Theme.primary
    }

    Column {
        id: contentColumn
        width: parent.width
        spacing: Theme.spacingM
    }
}
