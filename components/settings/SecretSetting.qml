import QtQuick
import qs.Common
import qs.DCommon.Widgets as DCommon
import qs.Widgets

Column {
    id: secretRoot

    required property var settings
    required property string settingKey
    required property string label
    property string description: ""
    property string linkUrl: ""
    property string placeholder: ""
    property string defaultValue: ""
    property string value: defaultValue
    property bool isInitialized: false

    width: parent ? parent.width : 400
    spacing: Theme.spacingS

    function loadValue() {
        if (!settings || !settings.pluginService)
            return;
        const loadedValue = settings.loadValue(settingKey, defaultValue);
        if (secretField.inputFocused && isInitialized)
            return;
        value = loadedValue;
        secretField.text = loadedValue;
        isInitialized = true;
    }

    function commit() {
        if (!isInitialized)
            return;
        if (secretField.text === value)
            return;
        value = secretField.text;
        settings.saveValue(settingKey, value);
    }

    Component.onCompleted: Qt.callLater(loadValue)

    StyledText {
        text: secretRoot.label
        font.pixelSize: Theme.fontSizeMedium
        font.weight: Theme.fontWeightMedium
        color: Theme.surfaceText
    }

    StyledText {
        width: parent.width
        visible: secretRoot.description !== ""
        text: secretRoot.description
        font.pixelSize: Theme.fontSizeSmall
        color: Theme.surfaceVariantText
        wrapMode: Text.WordWrap
    }

    Flow {
        width: parent.width
        spacing: Theme.spacingXS
        visible: secretRoot.linkUrl !== ""

        DCommon.DButton {
            text: "Open Key Page"
            iconName: "open_in_new"
            variant: "tonal"
            buttonHeight: 28
            horizontalPadding: Theme.spacingS
            onClicked: secretRoot.settings.openExternalUrl(secretRoot.linkUrl)
        }

        DCommon.DButton {
            text: "Copy Link"
            iconName: "content_copy"
            variant: "outlined"
            buttonHeight: 28
            horizontalPadding: Theme.spacingS
            onClicked: secretRoot.settings.copyToClipboard(secretRoot.linkUrl, secretRoot.label + " URL")
        }
    }

    DCommon.DTextField {
        id: secretField
        width: parent.width
        placeholderText: secretRoot.placeholder
        echoMode: TextInput.Password
        showPasswordToggle: true
        onEditingFinished: secretRoot.commit()
        onFocusStateChanged: hasFocus => {
            if (!hasFocus)
                secretRoot.commit();
        }
    }
}