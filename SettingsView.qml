import QtQuick
import QtQuick.Controls as Controls
import QtQuick.Layouts
import qs.Commons
import qs.Commons as Commons
import qs.Ui as Ui
import "SettingsSchema.js" as SettingsSchema
import "Gestures.js" as Gestures

Item {
    id: settingsView

    required property var controller
    required property var hostWindow

    // The plugin's text in the language picked in Omarchy, from i18n/.
    function tr(key) {
        return settingsView.controller.strings.t(key);
    }

    // Copies of options with their labels, descriptions, and hints in the
    // current language, keyed "option.<set>.<value>". The set is the setting
    // or option list they come from, so the same value can read differently in
    // two settings. Values stay as they are, and so does the English text when
    // a catalog has no entry for an option.
    function translatedOptions(set, options) {
        var strings = settingsView.controller.strings;
        var prefix = "option." + set + ".";
        return options.map(function (option) {
            var copy = Object.assign({}, option);
            copy.label = strings.t(prefix + option.value, option.label);
            if (option.description !== undefined)
                copy.description = strings.t(prefix + option.value + ".description", option.description);
            if (option.hint !== undefined)
                copy.hint = strings.t(prefix + option.value + ".hint", option.hint);
            return copy;
        });
    }
    // A gesture's actions: Exposé's, and Omarchy's default gestures that
    // Omarchy defines, the one whose default place this is marked with a star.
    function gestureOptions(slot) {
        var side = slot.slice(2) === "side";
        // Corner actions keep the corners' translations.
        var options = side ? translatedOptions("sideAction", SettingsSchema.sideActionOptions())
            : SettingsSchema.gestureActionOptions().map(function (option) {
                return (Gestures.isOmarchyAction(option.value) ? translatedOptions("gestureAction", [option])
                    : translatedOptions("cornerAction", [option]))[0];
            });
        var defined = settingsView.controller.omarchyGestures;
        return options.filter(function (option) {
            return !Gestures.isOmarchyAction(option.value) || Gestures.omarchyDefines(Gestures.omarchyHomes[option.value], defined);
        }).map(function (option) {
            return Gestures.omarchyHomes[option.value] === slot ? Object.assign({}, option, { label: option.label + "*" }) : option;
        });
    }
    // Gesture names by Gestures.js kind, and each slot's whole title, since
    // word order differs between languages.
    readonly property var gestureKindLabels: ({
        up: tr("settings.gestures.swipeUp"),
        down: tr("settings.gestures.swipeDown"),
        side: tr("settings.gestures.swipeSide"),
        pinch: tr("settings.gestures.pinch"),
        spread: tr("settings.gestures.spread")
    })
    readonly property var gestureTitles: ({
        "3-up": tr("settings.gestures.threeFingerSwipeUp"),
        "4-up": tr("settings.gestures.fourFingerSwipeUp"),
        "3-down": tr("settings.gestures.threeFingerSwipeDown"),
        "4-down": tr("settings.gestures.fourFingerSwipeDown"),
        "3-side": tr("settings.gestures.threeFingerSwipeSide"),
        "4-side": tr("settings.gestures.fourFingerSwipeSide"),
        "3-pinch": tr("settings.gestures.threeFingerPinch"),
        "4-pinch": tr("settings.gestures.fourFingerPinch"),
        "3-spread": tr("settings.gestures.threeFingerSpread"),
        "4-spread": tr("settings.gestures.fourFingerSpread")
    })
    readonly property var categories: [tr("settings.category.appearance"), tr("settings.category.windows"), tr("settings.category.windowLabels"), tr("settings.category.workspaces"), tr("settings.category.cornersAndGestures"), tr("settings.category.motion")]
    readonly property int navigationColumns: settingsDialog.narrow ? (settingsDialog.width < Style.space(540) ? 2 : 3) : 1
    readonly property int navigationRows: Math.ceil(categories.length / navigationColumns)
    readonly property var slideDirectionOptions: [
        { label: "Left", value: "left" },
        { label: "Right", value: "right" },
        { label: "Up", value: "up" },
        { label: "Down", value: "down" }
    ]

    component SettingSlider: Item {
        id: settingSlider
        property real from: 0
        property real to: 100
        property real value: 0
        property real stepSize: 1
        property string suffix: ""
        signal edited(real nextValue)
        signal committed(real nextValue)
        signal canceled()
        implicitWidth: Style.space(280)
        implicitHeight: Style.spacing.controlHeight
        activeFocusOnTab: true
        readonly property real span: Math.max(0.000001, to - from)
        readonly property real normalizedValue: Math.max(0, Math.min(1, (value - from) / span))

        function valueAt(position) {
            var availableWidth = Math.max(1, sliderTrackArea.width - sliderHandle.width);
            var normalized = Math.max(0, Math.min(1, (position - sliderHandle.width / 2) / availableWidth));
            var raw = settingSlider.from + normalized * settingSlider.span;
            if (settingSlider.stepSize <= 0)
                return raw;
            var stepped = settingSlider.from + Math.round((raw - settingSlider.from) / settingSlider.stepSize) * settingSlider.stepSize;
            return Math.max(settingSlider.from, Math.min(settingSlider.to, stepped));
        }

        function commitKeyboardValue(nextValue) {
            var next = Math.max(settingSlider.from, Math.min(settingSlider.to, nextValue));
            settingSlider.edited(next);
            settingSlider.committed(next);
        }

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            if (event.key === Qt.Key_Left)
                settingSlider.commitKeyboardValue(settingSlider.value - settingSlider.stepSize);
            else if (event.key === Qt.Key_Right)
                settingSlider.commitKeyboardValue(settingSlider.value + settingSlider.stepSize);
            else if (event.key === Qt.Key_Home)
                settingSlider.commitKeyboardValue(settingSlider.from);
            else if (event.key === Qt.Key_End)
                settingSlider.commitKeyboardValue(settingSlider.to);
            else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }

        RowLayout {
            anchors.fill: parent
            spacing: Style.spacing.md

            Item {
                id: sliderTrackArea
                Layout.fillWidth: true
                Layout.fillHeight: true

                Rectangle {
                    anchors.left: parent.left
                    anchors.right: parent.right
                    anchors.verticalCenter: parent.verticalCenter
                    // The track is value geometry, not a border.
                    height: Style.space(2)
                    color: Style.normalFillFor(Commons.Color.menu.text, Commons.Color.accent)
                }

                Rectangle {
                    anchors.left: parent.left
                    anchors.verticalCenter: parent.verticalCenter
                    width: parent.width * settingSlider.normalizedValue
                    height: Style.space(3)
                    color: Style.selectedStateColor(Commons.Color.menu.text, Commons.Color.accent)
                }

                ThemedControl {
                    id: sliderHandle
                    width: Style.space(12)
                    height: width
                    x: Math.round((parent.width - width) * settingSlider.normalizedValue)
                    anchors.verticalCenter: parent.verticalCenter
                    focused: settingSlider.activeFocus
                    hovered: sliderMouse.containsMouse
                    pressed: sliderMouse.pressed
                    color: stateColor
                }

                MouseArea {
                    id: sliderMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onPressed: function (mouse) {
                        settingSlider.forceActiveFocus();
                        settingSlider.edited(settingSlider.valueAt(mouse.x));
                    }
                    onPositionChanged: function (mouse) {
                        if (pressed)
                            settingSlider.edited(settingSlider.valueAt(mouse.x));
                    }
                    onReleased: function (mouse) {
                        settingSlider.committed(settingSlider.valueAt(mouse.x));
                    }
                    onCanceled: settingSlider.canceled()
                }
            }

            Text {
                Layout.preferredWidth: Style.space(52)
                horizontalAlignment: Text.AlignRight
                text: Math.round(settingSlider.value) + settingSlider.suffix
                textFormat: Text.PlainText
                color: sliderHandle.stateColor
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                font.bold: settingSlider.activeFocus
            }
        }
    }

    component SettingChoices: Flow {
        id: settingChoices
        Layout.fillWidth: true
        property var options: []
        property string value: ""
        signal chosen(string nextValue)
        spacing: Style.spacing.md
        Layout.minimumWidth: 0
        activeFocusOnTab: true

        // Arrows stop at either end; Space/Enter cycle through every option.
        function chooseOffset(offset, wrap) {
            var count = settingChoices.options.length;
            if (!count)
                return;
            var current = 0;
            for (var index = 0; index < count; index++)
                if (String(settingChoices.options[index].value) === settingChoices.value)
                    current = index;
            var next = wrap
                ? (current + offset + count) % count
                : Math.max(0, Math.min(count - 1, current + offset));
            if (next !== current)
                settingChoices.chosen(String(settingChoices.options[next].value));
        }

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            if (event.key === Qt.Key_Left)
                settingChoices.chooseOffset(-1, false);
            else if (event.key === Qt.Key_Right)
                settingChoices.chooseOffset(1, false);
            else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                settingChoices.chooseOffset(1, true);
            else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }

        Repeater {
            model: settingChoices.options

            delegate: ThemedControl {
                id: choice
                required property var modelData
                selected: String(modelData.value) === settingChoices.value
                focused: settingChoices.activeFocus && selected
                hovered: choiceMouse.containsMouse
                pressed: choiceMouse.pressed
                width: choiceLabel.implicitWidth + Style.spacing.controlPaddingX * 2
                height: Math.max(Style.spacing.controlHeight, choiceLabel.implicitHeight + Style.spacing.controlPaddingY * 2)

                Text {
                    id: choiceLabel
                    anchors.centerIn: parent
                    text: String(choice.modelData.label)
                    textFormat: Text.PlainText
                    color: choice.stateColor
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                    font.bold: choice.selected
                }

                MouseArea {
                    id: choiceMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        settingChoices.forceActiveFocus();
                        settingChoices.chosen(String(choice.modelData.value));
                    }
                }
            }
        }
    }

    component DisplayModeChoices: RowLayout {
        id: displayModeChoices
        Layout.fillWidth: true
        property string value: "mirrored"
        signal chosen(string nextValue)
        readonly property var options: settingsView.translatedOptions("multiMonitorMode", SettingsSchema.options("multiMonitorMode"))
        spacing: 0
        activeFocusOnTab: true

        function choose(index) {
            var next = Math.max(0, Math.min(displayModeChoices.options.length - 1, index));
            var value = String(displayModeChoices.options[next].value);
            if (value !== displayModeChoices.value)
                displayModeChoices.chosen(value);
        }

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            var current = 0;
            for (var index = 0; index < displayModeChoices.options.length; index++)
                if (displayModeChoices.options[index].value === displayModeChoices.value)
                    current = index;
            if (event.key === Qt.Key_Left)
                displayModeChoices.choose(current - 1);
            else if (event.key === Qt.Key_Right)
                displayModeChoices.choose(current + 1);
            else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                displayModeChoices.choose((current + 1) % displayModeChoices.options.length);
            else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }

        Repeater {
            model: displayModeChoices.options

            delegate: ThemedControl {
                id: displayModeChoice
                required property var modelData
                selected: String(modelData.value) === displayModeChoices.value
                focused: displayModeChoices.activeFocus && selected
                hovered: displayModeMouse.containsMouse
                pressed: displayModeMouse.pressed
                Layout.fillWidth: true
                Layout.preferredHeight: displayModeText.implicitHeight + Style.spacing.md * 2

                ColumnLayout {
                    id: displayModeText
                    anchors.fill: parent
                    anchors.margins: Style.spacing.md
                    spacing: Style.spacing.xs

                    Text {
                        Layout.fillWidth: true
                        text: String(displayModeChoice.modelData.label)
                        textFormat: Text.PlainText
                        color: displayModeChoice.stateColor
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.body
                        font.bold: displayModeChoice.selected
                    }

                    Text {
                        Layout.fillWidth: true
                        text: String(displayModeChoice.modelData.description)
                        textFormat: Text.PlainText
                        color: Commons.Color.menu.text
                        opacity: 0.45
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                        wrapMode: Text.Wrap
                    }
                }

                MouseArea {
                    id: displayModeMouse
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: {
                        displayModeChoices.forceActiveFocus();
                        displayModeChoices.chosen(String(displayModeChoice.modelData.value));
                    }
                }
            }
        }
    }

    component SettingsCategoryButton: ThemedControl {
        id: categoryButton
        property int categoryIndex: 0
        property int categoryCount: 1
        property string label: ""
        property bool horizontal: false
        property int navigationColumns: 1
        focused: activeFocus
        pressed: categoryMouse.pressed
        signal chosen(int nextIndex)
        implicitWidth: Style.space(horizontal ? 140 : 200)
        implicitHeight: Style.space(horizontal ? 52 : 48)
        activeFocusOnTab: selected

        signal entered()

        function choose(nextIndex) {
            categoryButton.chosen(Math.max(0, Math.min(categoryButton.categoryCount - 1, nextIndex)));
        }

        // Navigate the sidebar or wrapped category grid. Enter/Space moves
        // into the page; Down from the grid’s last row also enters it.
        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsTab(event))
                return;
            var previousKey = categoryButton.horizontal ? Qt.Key_Left : Qt.Key_Up;
            var nextKey = categoryButton.horizontal ? Qt.Key_Right : Qt.Key_Down;
            var enterKey = categoryButton.horizontal ? Qt.Key_Down : Qt.Key_Right;
            if (event.key === previousKey)
                categoryButton.choose(categoryButton.categoryIndex - 1);
            else if (event.key === nextKey)
                categoryButton.choose(categoryButton.categoryIndex + 1);
            else if (event.key === Qt.Key_Home)
                categoryButton.choose(0);
            else if (event.key === Qt.Key_End)
                categoryButton.choose(categoryButton.categoryCount - 1);
            else if (categoryButton.horizontal && event.key === Qt.Key_Up)
                categoryButton.choose(Math.max(0, categoryButton.categoryIndex - categoryButton.navigationColumns));
            else if (categoryButton.horizontal && event.key === Qt.Key_Down
                    && categoryButton.categoryIndex + categoryButton.navigationColumns < categoryButton.categoryCount)
                categoryButton.choose(categoryButton.categoryIndex + categoryButton.navigationColumns);
            else if (event.key === enterKey
                    || event.key === Qt.Key_Space
                    || event.key === Qt.Key_Return
                    || event.key === Qt.Key_Enter)
                categoryButton.entered();
            else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }

        RowLayout {
            anchors.fill: parent
            anchors.leftMargin: Style.space(categoryButton.horizontal ? 8 : 18)
            anchors.rightMargin: Style.space(categoryButton.horizontal ? 8 : 18)
            spacing: Style.spacing.md

            Text {
                Layout.preferredWidth: Style.space(18)
                text: String(categoryButton.categoryIndex + 1)
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignHCenter
                color: categoryButton.stateColor
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.caption
                font.bold: categoryButton.selected
            }

            Text {
                Layout.fillWidth: true
                text: categoryButton.label
                textFormat: Text.PlainText
                horizontalAlignment: Text.AlignLeft
                color: categoryButton.stateColor
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.bodySmall
                font.bold: categoryButton.selected
                elide: Text.ElideRight
            }

        }

        MouseArea {
            id: categoryMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onEntered: categoryButton.hovered = true
            onExited: categoryButton.hovered = false
            onPressed: categoryButton.forceActiveFocus()
            onClicked: categoryButton.choose(categoryButton.categoryIndex)
        }
    }

    component SettingsDivider: ThemeDivider {}

    component SettingRow: ColumnLayout {
        id: settingRow
        default property alias controls: rowControls.data
        property string label: ""
        property string description: ""
        property bool stacked: settingsDialog.narrow
        objectName: "settingRow"
        Layout.fillWidth: true
        spacing: Style.spacing.sm
        opacity: enabled ? 1 : 0.45

        SettingsDivider { Layout.fillWidth: true }

        GridLayout {
            Layout.fillWidth: true
            Layout.topMargin: Style.spacing.sm
            columns: settingRow.stacked ? 1 : 2
            columnSpacing: Style.spacing.md
            rowSpacing: Style.spacing.sm

            Text {
                Layout.fillWidth: true
                Layout.preferredWidth: settingRow.stacked ? -1 : Style.space(180)
                text: settingRow.label
                textFormat: Text.PlainText
                color: Commons.Color.menu.text
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                wrapMode: Text.WordWrap
            }

            RowLayout {
                id: rowControls
                Layout.fillWidth: true
                Layout.preferredWidth: Style.space(320)
                spacing: 0
            }
        }

        Text {
            Layout.fillWidth: true
            text: settingRow.description
            textFormat: Text.PlainText
            color: Commons.Color.menu.text
            opacity: 0.65
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
            wrapMode: Text.WordWrap
        }
    }

    // One corner in the Hot corners group: an icon of the corner, its label,
    // and its choices, without a divider or description of its own.
    component CornerRow: GridLayout {
        id: cornerRow
        default property alias controls: cornerControls.data
        property string label: ""
        property string position: ""
        objectName: "settingRow"
        Layout.fillWidth: true
        columns: settingsDialog.narrow ? 1 : 2
        columnSpacing: Style.spacing.md
        rowSpacing: Style.spacing.xs

        RowLayout {
            Layout.fillWidth: true
            Layout.preferredWidth: settingsDialog.narrow ? -1 : Style.space(180)
            spacing: Style.spacing.sm

            Rectangle {
                implicitWidth: Style.space(16)
                implicitHeight: Style.space(12)
                radius: Style.space(2)
                color: "transparent"
                border.color: Commons.Color.menu.text
                border.width: 1
                opacity: 0.65

                Rectangle {
                    readonly property int inset: Style.space(2)
                    width: Style.space(5)
                    height: Style.space(4)
                    radius: 1
                    x: cornerRow.position.indexOf("-left") !== -1 ? inset : parent.width - width - inset
                    y: cornerRow.position.indexOf("top-") === 0 ? inset : parent.height - height - inset
                    color: Commons.Color.menu.text
                }
            }

            Text {
                Layout.fillWidth: true
                text: cornerRow.label
                textFormat: Text.PlainText
                color: Commons.Color.menu.text
                font.family: Style.font.menuFamily
                font.pixelSize: Style.font.body
                wrapMode: Text.WordWrap
            }
        }

        GridLayout {
            id: cornerControls
            Layout.fillWidth: true
            Layout.preferredWidth: Style.space(320)
            // Rows without a command field still share widths with those that
            // have one, so every dropdown starts at the same x.
            Layout.maximumWidth: Number.POSITIVE_INFINITY
            columns: settingsDialog.narrow ? 1 : 2
            columnSpacing: Style.spacing.sm
            rowSpacing: Style.spacing.xs
        }
    }

    // A corner's action: the current one on a button that opens the grouped
    // list. Left/Right step through the actions as SettingChoices do,
    // Space/Enter open the list, and Up/Down keep moving between controls.
    component SettingDropdown: ThemedControl {
        id: settingDropdown
        property var options: []
        property string value: ""
        signal chosen(string nextValue)
        readonly property int currentIndex: {
            for (var index = 0; index < settingDropdown.options.length; index++)
                if (String(settingDropdown.options[index].value) === settingDropdown.value)
                    return index;
            return -1;
        }
        focused: activeFocus || dropdownPopup.opened
        hovered: dropdownMouse.containsMouse
        pressed: dropdownMouse.pressed
        implicitWidth: Style.space(168)
        implicitHeight: Style.spacing.controlHeight
        activeFocusOnTab: true

        function step(offset) {
            var next = Math.max(0, Math.min(settingDropdown.options.length - 1, settingDropdown.currentIndex + offset));
            if (next !== settingDropdown.currentIndex)
                settingDropdown.chosen(String(settingDropdown.options[next].value));
        }

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            // Changing a corner can stall the shell past the key-repeat delay,
            // and the repeat would then skip an action; the list is the way
            // to move far.
            if ((event.key === Qt.Key_Left || event.key === Qt.Key_Right) && event.isAutoRepeat) {
                event.accepted = true;
                return;
            }
            if (event.key === Qt.Key_Left)
                settingDropdown.step(-1);
            else if (event.key === Qt.Key_Right)
                settingDropdown.step(1);
            else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                dropdownPopup.open();
            else {
                event.accepted = false;
                return;
            }
            event.accepted = true;
        }

        Text {
            anchors.left: parent.left
            anchors.right: dropdownChevron.left
            anchors.verticalCenter: parent.verticalCenter
            anchors.leftMargin: Style.spacing.controlPaddingX
            anchors.rightMargin: Style.spacing.sm
            text: settingDropdown.currentIndex >= 0 ? String(settingDropdown.options[settingDropdown.currentIndex].label) : ""
            textFormat: Text.PlainText
            color: settingDropdown.stateColor
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
            elide: Text.ElideRight
        }

        Text {
            id: dropdownChevron
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            anchors.rightMargin: Style.spacing.controlPaddingX
            text: "▾"
            color: settingDropdown.stateColor
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
        }

        MouseArea {
            id: dropdownMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onPressed: settingDropdown.forceActiveFocus()
            onClicked: dropdownPopup.opened ? dropdownPopup.close() : dropdownPopup.open()
        }

        Controls.Popup {
            id: dropdownPopup
            property int highlighted: 0
            y: settingDropdown.height + Style.spacing.xs
            width: Math.max(settingDropdown.width, Style.space(200))
            margins: Style.spacing.md
            padding: Style.spacing.xs
            closePolicy: Controls.Popup.CloseOnEscape | Controls.Popup.CloseOnPressOutsideParent

            onOpened: {
                dropdownPopup.highlighted = Math.max(0, settingDropdown.currentIndex);
                dropdownList.forceActiveFocus();
            }
            onClosed: settingDropdown.forceActiveFocus()

            function choose(index) {
                dropdownPopup.close();
                if (index !== settingDropdown.currentIndex)
                    settingDropdown.chosen(String(settingDropdown.options[index].value));
            }

            background: Ui.BorderSurface {
                readonly property color menu: Commons.Color.menu.background
                radius: Style.cornerRadius
                color: Qt.rgba(menu.r, menu.g, menu.b, 1)
                borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.foreground, Style.normalBorderWidth)
            }

            contentItem: Column {
                id: dropdownList
                spacing: 0
                focus: true

                Keys.onPressed: function (event) {
                    var count = settingDropdown.options.length;
                    if (event.key === Qt.Key_Down)
                        dropdownPopup.highlighted = Math.min(count - 1, dropdownPopup.highlighted + 1);
                    else if (event.key === Qt.Key_Up)
                        dropdownPopup.highlighted = Math.max(0, dropdownPopup.highlighted - 1);
                    else if (event.key === Qt.Key_Space || event.key === Qt.Key_Return || event.key === Qt.Key_Enter)
                        dropdownPopup.choose(dropdownPopup.highlighted);
                    else if (event.key === Qt.Key_Escape || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                        dropdownPopup.close();
                    event.accepted = true;
                }

                Repeater {
                    model: settingDropdown.options

                    delegate: Column {
                        id: dropdownEntry
                        required property var modelData
                        required property int index
                        readonly property string group: String(modelData.group || "")
                        readonly property bool startsGroup: index === 0
                            || String(settingDropdown.options[index - 1].group || "") !== group
                        // Exposé's and Omarchy's actions get a heading; the
                        // single-entry groups after them only a divider.
                        readonly property bool headed: group === "Exposé" || group === "Omarchy"
                        width: parent ? parent.width : 0

                        ThemeDivider {
                            width: parent.width
                            visible: dropdownEntry.startsGroup && dropdownEntry.index > 0
                        }

                        Text {
                            visible: dropdownEntry.startsGroup && dropdownEntry.headed
                            leftPadding: Style.spacing.controlPaddingX
                            topPadding: Style.spacing.sm
                            bottomPadding: Style.spacing.xs
                            text: dropdownEntry.group
                            textFormat: Text.PlainText
                            color: Commons.Color.menu.text
                            opacity: 0.65
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.caption
                            font.capitalization: Font.AllUppercase
                        }

                        // A plain fill per row, as the shell's own Dropdown
                        // draws them; a bordered control per row reads as a
                        // stack of buttons under themes with control borders.
                        Rectangle {
                            id: dropdownRow
                            readonly property bool selected: dropdownEntry.index === settingDropdown.currentIndex
                            readonly property bool highlighted: dropdownEntry.index === dropdownPopup.highlighted
                            readonly property color stateColor: highlighted
                                ? Style.hoverStateColor(Commons.Color.menu.text, Commons.Color.accent)
                                : selected ? Style.selectedStateColor(Commons.Color.menu.text, Commons.Color.accent)
                                : Commons.Color.menu.text
                            width: parent.width
                            height: Style.spacing.controlHeight
                            radius: Style.cornerRadius
                            color: highlighted ? Style.hoverFillFor(Commons.Color.menu.text, Commons.Color.accent)
                                : selected ? Style.selectedFillFor(Commons.Color.menu.text, Commons.Color.accent)
                                : "transparent"

                            Text {
                                anchors.left: parent.left
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.leftMargin: Style.spacing.controlPaddingX
                                text: String(dropdownEntry.modelData.label)
                                textFormat: Text.PlainText
                                color: dropdownRow.stateColor
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.bodySmall
                                font.bold: dropdownRow.selected
                            }

                            Text {
                                anchors.right: parent.right
                                anchors.verticalCenter: parent.verticalCenter
                                anchors.rightMargin: Style.spacing.controlPaddingX
                                visible: text !== ""
                                text: String(dropdownEntry.modelData.hint || "")
                                textFormat: Text.PlainText
                                color: Commons.Color.menu.text
                                opacity: 0.65
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                            }

                            MouseArea {
                                anchors.fill: parent
                                hoverEnabled: true
                                cursorShape: Qt.PointingHandCursor
                                onEntered: dropdownPopup.highlighted = dropdownEntry.index
                                onClicked: dropdownPopup.choose(dropdownEntry.index)
                            }
                        }
                    }
                }
            }
        }
    }

    // One gesture on one finger count: its action, or "In use" when a gesture
    // of the user's own comes first. See Gestures.cell.
    component GestureCell: Item {
        id: gestureCell
        property string slot: ""
        readonly property var shown: gestureCell.slot ? settingsView.controller.gestureCell(gestureCell.slot) : ({ value: "off", inUse: false })
        readonly property bool taken: gestureCell.shown.inUse
        readonly property alias dropdown: cellDropdown
        Layout.fillWidth: true
        Layout.preferredWidth: Style.space(150)
        implicitHeight: Style.spacing.controlHeight

        SettingDropdown {
            id: cellDropdown
            anchors.fill: parent
            visible: !gestureCell.taken
            value: gestureCell.shown.value
            options: settingsView.gestureOptions(gestureCell.slot)
            onChosen: function (value) { settingsView.controller.setSetting(Gestures.keyFor(gestureCell.slot), value); }
        }

        Text {
            anchors.left: parent.left
            anchors.leftMargin: Style.spacing.controlPaddingX
            anchors.verticalCenter: parent.verticalCenter
            visible: gestureCell.taken
            text: settingsView.tr("settings.gestures.inUse")
            textFormat: Text.PlainText
            color: Commons.Color.menu.text
            opacity: 0.45
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
        }
    }

    // A row of the gesture grid: the label column, then one column per finger
    // count. Rows share these widths, so the columns line up.
    component GestureGridRow: RowLayout {
        id: gridRow
        default property alias content: gridCells.data
        property string label: ""
        property bool heading: false
        objectName: "settingRow"
        Layout.fillWidth: true
        spacing: Style.spacing.sm

        Text {
            Layout.preferredWidth: settingsDialog.narrow ? Style.space(96) : Style.space(180)
            Layout.alignment: Qt.AlignVCenter
            text: gridRow.label
            textFormat: Text.PlainText
            color: Commons.Color.menu.text
            opacity: gridRow.heading ? 0.65 : 1
            font.family: Style.font.menuFamily
            font.pixelSize: gridRow.heading ? Style.font.caption : Style.font.body
            wrapMode: Text.WordWrap
        }

        RowLayout {
            id: gridCells
            Layout.fillWidth: true
            spacing: Style.spacing.sm
        }
    }

    // A gesture's row of the grid: its action on three and on four fingers.
    component GestureActionRow: GestureGridRow {
        id: actionRow
        property var kind: null
        readonly property var cells: [threeFingers.dropdown, fourFingers.dropdown]
        label: actionRow.kind ? settingsView.gestureKindLabels[actionRow.kind.name] : ""

        GestureCell { id: threeFingers; slot: actionRow.kind ? Gestures.slotFor(3, actionRow.kind.name) : "" }
        GestureCell { id: fourFingers; slot: actionRow.kind ? Gestures.slotFor(4, actionRow.kind.name) : "" }
    }

    // The command of a gesture, shown while its action is Command.
    component GestureCommandRow: GestureGridRow {
        id: commandRow
        property string slot: ""
        readonly property alias field: gestureCommandField
        label: settingsView.gestureTitles[commandRow.slot] || ""
        visible: commandRow.slot !== "" && settingsView.controller.gestureCell(commandRow.slot).value === "command"
            && !settingsView.controller.gestureCell(commandRow.slot).inUse

        SettingCommandField {
            id: gestureCommandField
            Layout.fillWidth: true
            slot: commandRow.slot
        }
    }

    // A column heading of the gesture grid.
    component GestureHeading: Text {
        Layout.fillWidth: true
        Layout.preferredWidth: Style.space(150)
        leftPadding: Style.spacing.controlPaddingX
        textFormat: Text.PlainText
        color: Commons.Color.menu.text
        opacity: 0.65
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        elide: Text.ElideRight
    }

    // The shell command a corner or a gesture runs, saved on Enter or when
    // focus leaves. Set position for a corner, slot for a gesture.
    component SettingCommandField: Ui.TextField {
        id: commandField
        property string position: ""
        property string slot: ""
        readonly property string stored: commandField.slot
            ? settingsView.controller.gestureCommands[commandField.slot] || ""
            : settingsView.controller.hotCornerCommands[commandField.position] || ""

        function save() {
            if (commandField.slot)
                settingsView.controller.setGestureCommand(commandField.slot, commandField.text);
            else
                settingsView.controller.setHotCornerCommand(commandField.position, commandField.text);
        }
        foreground: Commons.Color.menu.text
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.bodySmall
        placeholderText: settingsView.tr("settings.hotCorners.commandPlaceholder")
        activeFocusOnTab: true

        // Follows the stored command except while being edited.
        Binding on text {
            when: !commandField.activeFocus
            value: commandField.stored
            restoreMode: Binding.RestoreNone
        }

        Keys.onPressed: function (event) {
            if (event.key === Qt.Key_Up || event.key === Qt.Key_Down
                    || event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab)
                settingsView.controller.handleSettingsNavigation(event);
            // Escape closes settings before the field loses focus, which
            // would drop the edit, so it is saved first and Escape goes on.
            else if (event.key === Qt.Key_Escape) {
                commandField.save();
                event.accepted = false;
            }
        }
        onEditingFinished: commandField.save()
    }

    component SettingsPage: Flickable {
        id: settingsPage
        default property alias settings: pageColumn.data
        property int categoryIndex: 0
        property string title: ""
        anchors.fill: parent
        anchors.margins: Style.space(settingsDialog.narrow ? 20 : 28)
        visible: settingsView.controller.settingsCategoryIndex === categoryIndex
        enabled: visible
        clip: true
        contentWidth: width
        contentHeight: pageColumn.implicitHeight
        flickableDirection: Flickable.VerticalFlick
        boundsBehavior: Flickable.StopAtBounds

        // Scrolls as far as Omarchy's own lists. Omarchy's Ui.WheelScroll does
        // the same, but only exists since Omarchy 4.6.
        WheelHandler {
            acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
            target: null
            onWheel: function (event) {
                var delta = event.pixelDelta.y * (Style.touchpadScrollFactor || 3)
                    || event.angleDelta.y / 120 * Style.space(40) * 3;
                event.accepted = delta !== 0;
                if (delta === 0)
                    return;
                var bottom = Math.max(0, settingsPage.contentHeight - settingsPage.height);
                settingsPage.contentY = Math.max(0, Math.min(bottom, settingsPage.contentY - delta));
            }
        }

        function reveal(item) {
            var row = item;
            while (row.parent && row.parent !== settingsPage.contentItem && row.objectName !== "settingRow")
                row = row.parent;
            var top = row.mapToItem(settingsPage.contentItem, 0, 0).y;
            var bottom = top + row.height;
            if (top < contentY || row.height > height)
                contentY = Math.max(0, top);
            else if (bottom > contentY + height)
                contentY = Math.min(Math.max(0, contentHeight - height), bottom - height);
        }

        Rectangle {
            parent: settingsPage
            anchors.right: parent.right
            width: Style.space(2)
            height: settingsPage.height * settingsPage.visibleArea.heightRatio
            y: settingsPage.height * settingsPage.visibleArea.yPosition
            color: Commons.Color.menu.text
            opacity: 0.35
            visible: settingsPage.contentHeight > settingsPage.height
        }

        ColumnLayout {
            id: pageColumn
            width: settingsPage.width - Style.spacing.md
            spacing: Style.spacing.lg

            ColumnLayout {
                Layout.fillWidth: true
                spacing: Style.spacing.xs

                Text {
                    Layout.fillWidth: true
                    text: settingsView.categories[settingsPage.categoryIndex]
                    textFormat: Text.PlainText
                    color: Commons.Color.accent
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.caption
                    font.bold: true
                    font.capitalization: Font.AllUppercase
                }

                Text {
                    Layout.fillWidth: true
                    text: settingsPage.title
                    textFormat: Text.PlainText
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.heading
                    font.bold: true
                    wrapMode: Text.WordWrap
                }
            }
        }
    }

    function revealSettingsItem(item) {
        for (var parent = item.parent; parent; parent = parent.parent) {
            if (parent instanceof Flickable) {
                parent.reveal(item);
                return;
            }
        }
    }

    component SettingToggle: Item {
        id: settingToggle
        property bool checked: false
        signal toggled(bool checked)
        // Wide enough for the longer state label, so a translation never runs
        // under the switch and the switch does not move when it is toggled.
        implicitWidth: Math.max(Style.space(72), Math.max(onLabelMetrics.advanceWidth, offLabelMetrics.advanceWidth) + Style.space(8) + toggleTrack.width)
        implicitHeight: Style.spacing.controlHeight
        activeFocusOnTab: true

        TextMetrics {
            id: onLabelMetrics
            text: settingsView.tr("settings.on")
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
        }

        TextMetrics {
            id: offLabelMetrics
            text: settingsView.tr("settings.off")
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
        }

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) {
                event.accepted = false;
                return;
            }
            settingToggle.toggled(!settingToggle.checked);
            event.accepted = true;
        }

        Text {
            anchors.left: parent.left
            anchors.verticalCenter: parent.verticalCenter
            text: settingToggle.checked ? settingsView.tr("settings.on") : settingsView.tr("settings.off")
            textFormat: Text.PlainText
            color: Commons.Color.menu.text
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.caption
        }

        ThemedControl {
            id: toggleTrack
            selected: settingToggle.checked
            anchors.right: parent.right
            anchors.verticalCenter: parent.verticalCenter
            width: Style.space(30)
            height: Style.space(14)

            Rectangle {
                width: Style.space(10)
                height: width
                anchors.verticalCenter: parent.verticalCenter
                x: settingToggle.checked ? parent.width - width - Style.space(2) : Style.space(2)
                color: toggleTrack.stateColor
                radius: Math.min(Style.cornerRadius, height / 2)
                Behavior on x { NumberAnimation { duration: Style.duration(100) } }
            }
        }

        ThemedControl {
            anchors.fill: parent
            anchors.margins: -Style.space(4)
            visible: settingToggle.activeFocus
            focused: true
            color: "transparent"
        }

        MouseArea {
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            onPressed: settingToggle.forceActiveFocus()
            onClicked: settingToggle.toggled(!settingToggle.checked)
        }
    }

    component DialogButton: ThemedControl {
        id: dialogButton
        property string label: ""
        property bool destructive: false
        focused: activeFocus
        pressed: dialogMouse.pressed
        signal clicked()
        implicitWidth: buttonLabel.implicitWidth + Style.spacing.controlPaddingX * 2
        implicitHeight: Math.max(Style.spacing.controlHeight, buttonLabel.implicitHeight + Style.spacing.controlPaddingY * 2)
        activeFocusOnTab: true
        opacity: enabled ? 1 : 0.38

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            if (!enabled || (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter)) {
                event.accepted = false;
                return;
            }
            dialogButton.clicked();
            event.accepted = true;
        }

        Text {
            id: buttonLabel
            anchors.centerIn: parent
            text: dialogButton.label
            textFormat: Text.PlainText
            color: dialogButton.destructive ? Commons.Color.urgent : dialogButton.stateColor
            font.family: Style.font.menuFamily
            font.pixelSize: Style.font.bodySmall
            font.bold: dialogButton.destructive
        }

        MouseArea {
            id: dialogMouse
            anchors.fill: parent
            enabled: dialogButton.enabled
            hoverEnabled: true
            cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
            onEntered: dialogButton.hovered = true
            onExited: dialogButton.hovered = false
            onPressed: dialogButton.forceActiveFocus()
            onClicked: dialogButton.clicked()
        }
    }

    // A web link at the foot of the sidebar. It opens in the browser and
    // closes Exposé, which would otherwise cover the page.
    component SettingsLink: Text {
        id: settingsLink
        required property string url
        readonly property bool lit: activeFocus || linkMouse.containsMouse
        Layout.maximumWidth: parent ? parent.width : implicitWidth
        textFormat: Text.PlainText
        wrapMode: Text.WordWrap
        color: activeFocus ? Style.focusStateColor(Commons.Color.menu.text, Commons.Color.accent)
            : linkMouse.containsMouse ? Style.hoverStateColor(Commons.Color.menu.text, Commons.Color.accent)
            : Commons.Color.menu.text
        opacity: lit ? 1 : 0.5
        font.family: Style.font.menuFamily
        font.pixelSize: Style.font.caption
        font.underline: lit
        activeFocusOnTab: true

        function open() {
            Util.execArgv(["omarchy-launch-browser", settingsLink.url]);
            settingsView.controller.dismiss();
        }

        Keys.onPressed: function (event) {
            if (settingsView.controller.handleSettingsNavigation(event))
                return;
            if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) {
                event.accepted = false;
                return;
            }
            settingsLink.open();
            event.accepted = true;
        }

        MouseArea {
            id: linkMouse
            anchors.fill: parent
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onClicked: settingsLink.open()
        }
    }

    anchors.fill: parent

    function availableFocusItems(candidates) {
        var items = [];
        for (var index = 0; index < candidates.length; index++) {
            var candidate = candidates[index];
            if (candidate && candidate.visible && candidate.enabled)
                items.push(candidate);
        }
        return items;
    }

    // Desktop works only on floating workspaces, so the corner group says so
    // while any corner uses it.
    readonly property bool desktopCornerUsed: {
        var actions = settingsView.controller.hotCornerActions;
        for (var position in actions)
            if (actions[position] === "desktop")
                return true;
        return false;
    }

    function settingsFocusItems() {
        var categoryButton = settingsCategoryRepeater.itemAt(settingsView.controller.settingsCategoryIndex);
        var controls = [
            [backgroundModeChoices, backgroundBlurSlider, backgroundDimSlider, bottomTextToggle],
            [livePreviewsToggle, selectionStyleChoices, previewPlacementChoices, movePointerToggle, minimizeFloatingToggle, closeButtonToggle, closeButtonSideChoices, reorderWindowsToggle],
            [windowFooterChoices, workspaceLabelStyleChoices],
            [initialWorkspaceScopeChoices, displayModeChoicesControl, specialWorkspacesToggle, workspaceStripToggle, workspaceDragToggle, workspaceStripIconsToggle, workspaceStripMinimumSlider],
            [hotCornerToggle, hotCornerTopLeftAction, hotCornerTopLeftCommand, hotCornerTopRightAction, hotCornerTopRightCommand, hotCornerBottomLeftAction, hotCornerBottomLeftCommand, hotCornerBottomRightAction, hotCornerBottomRightCommand, hotCornerAllDisplaysToggle, hotCornerIgnoreFullscreenToggle, hotCornerDelaySlider].concat(settingsView.gestureFocusItems(), [swipeWorkspacesInOverviewToggle, pauseWorkspaceSwipesToggle, workspaceSwipeSpeedSlider]),
            [motionAnimateButton, animationStyleChoices, animationSameSpeedToggle, slideDirectionChoices, slideDirectionInChoices, slideDirectionOutChoices, animationSpeedSlider, animationInSlider, animationOutSlider, gestureFollowsFingersToggle]
        ];
        return settingsView.availableFocusItems([categoryButton].concat(controls[settingsView.controller.settingsCategoryIndex] || [],
            [githubLink, marketplaceLink, sponsorLink]));
    }

    // The gesture grid's dropdowns row by row, then their command fields.
    function gestureFocusItems() {
        var items = [];
        for (var row = 0; row < gestureRows.count; row++) {
            var actionRow = gestureRows.itemAt(row) as GestureActionRow;
            if (actionRow)
                items = items.concat(actionRow.cells);
        }
        for (var index = 0; index < gestureCommandRows.count; index++) {
            var commandRow = gestureCommandRows.itemAt(index) as GestureCommandRow;
            if (commandRow)
                items.push(commandRow.field);
        }
        return items;
    }

    function footerConfirmationFocusItems() {
        return settingsView.availableFocusItems([
            footerHideAcknowledgement,
            footerHideCancelButton,
            footerHideConfirmButton
        ]);
    }

    function moveFocus(items, forward, forwardFallbackIndex, wrap) {
        if (!items.length)
            return;
        var focusedIndex = -1;
        for (var index = 0; index < items.length; index++) {
            if (items[index].activeFocus) {
                focusedIndex = index;
                break;
            }
        }
        var nextIndex;
        if (focusedIndex < 0)
            nextIndex = forward ? Math.min(forwardFallbackIndex, items.length - 1) : items.length - 1;
        else if (wrap)
            nextIndex = (focusedIndex + (forward ? 1 : items.length - 1)) % items.length;
        else
            nextIndex = focusedIndex + (forward ? 1 : -1);
        if (nextIndex < 0 || nextIndex >= items.length)
            return;
        settingsView.controller.focusSettingsItem(items[nextIndex]);
        settingsView.revealSettingsItem(items[nextIndex]);
    }

    // Whether keyboard focus is on a visible item inside the settings.
    function holdsFocus() {
        var item = settingsView.Window.activeFocusItem;
        if (!item || !item.visible)
            return false;
        for (; item; item = item.parent)
            if (item === settingsView)
                return true;
        return false;
    }

    function focusSettingsCategory() {
        var categoryButton = settingsCategoryRepeater.itemAt(settingsView.controller.settingsCategoryIndex);
        if (categoryButton)
            categoryButton.forceActiveFocus();
    }

    function moveSettingsFocus(forward, wrap) {
        settingsView.moveFocus(settingsView.settingsFocusItems(), forward, 1, wrap);
    }

    function focusFirstSettingsControl() {
        var items = settingsView.settingsFocusItems();
        if (items.length > 1) {
            settingsView.controller.focusSettingsItem(items[1]);
            settingsView.revealSettingsItem(items[1]);
        }
    }

    function moveFooterConfirmationFocus(forward, wrap) {
        settingsView.moveFocus(settingsView.footerConfirmationFocusItems(), forward, 0, wrap);
    }

    MouseArea {
        anchors.fill: parent
        onClicked: settingsView.controller.closeSettings()
    }

    Ui.BorderSurface {
        id: settingsDialog
        readonly property bool narrow: width < Style.space(760)
        anchors.centerIn: parent
        width: Math.min(Style.space(920), parent.width - Style.space(80))
        height: Math.min(Style.space(narrow ? 720 : 640), parent.height - Style.space(80))
        radius: Style.cornerRadius
        color: Commons.Color.menu.background
        borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.foreground, Style.normalBorderWidth)
        enabled: !settingsView.controller.footerHideConfirmationOpen

        MouseArea {
            anchors.fill: parent
            onClicked: function (mouse) { mouse.accepted = true; }
        }

        ColumnLayout {
            anchors.fill: parent
            spacing: 0

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Style.space(66)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(24)
                    anchors.rightMargin: Style.space(24)
                    spacing: Style.spacing.lg

                    Text {
                        text: settingsView.tr("settings.title")
                        textFormat: Text.PlainText
                        color: Commons.Color.menu.text
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.heading
                        font.bold: true
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        visible: !settingsDialog.narrow
                        text: settingsView.tr("settings.keysHint")
                        textFormat: Text.PlainText
                        color: Commons.Color.menu.text
                        opacity: 0.5
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                    }
                }
            }

            SettingsDivider { Layout.fillWidth: true }

            GridLayout {
                Layout.fillWidth: true
                Layout.fillHeight: true
                columns: settingsDialog.narrow ? 1 : 2
                columnSpacing: 0
                rowSpacing: 0

                Item {
                    Layout.fillWidth: settingsDialog.narrow
                    Layout.fillHeight: !settingsDialog.narrow
                    Layout.preferredWidth: settingsDialog.narrow ? 0 : Style.space(218)
                    Layout.preferredHeight: settingsDialog.narrow ? Style.space(52) * settingsView.navigationRows : 0

                    GridLayout {
                        id: categoryGrid
                        anchors.top: parent.top
                        anchors.left: parent.left
                        anchors.right: parent.right
                        columns: settingsView.navigationColumns
                        columnSpacing: 0
                        rowSpacing: 0

                        Repeater {
                            id: settingsCategoryRepeater
                            model: settingsView.categories

                            delegate: SettingsCategoryButton {
                                required property int index
                                required property var modelData
                                Layout.fillWidth: true
                                Layout.preferredHeight: Style.space(settingsDialog.narrow ? 52 : 48)
                                categoryIndex: index
                                categoryCount: settingsCategoryRepeater.count
                                label: String(modelData)
                                selected: settingsView.controller.settingsCategoryIndex === index
                                horizontal: settingsDialog.narrow
                                navigationColumns: settingsView.navigationColumns
                                onChosen: function (nextIndex) {
                                    settingsView.controller.settingsCategoryIndex = nextIndex;
                                    var nextButton = settingsCategoryRepeater.itemAt(nextIndex);
                                    if (nextButton)
                                        nextButton.forceActiveFocus();
                                }
                                onEntered: settingsView.hostWindow.focusFirstSettingsControl()
                            }
                        }
                    }

                    // The version and where to star, heart, or sponsor Exposé,
                    // in the sidebar's free space. Left out of the narrow
                    // layout, and faded out and disabled rather than hidden in
                    // a sidebar too short to hold it: a hidden layout loses
                    // its height, so it would always seem to fit again.
                    ColumnLayout {
                        id: aboutLinks
                        readonly property string version: String((settingsView.controller.manifest
                            && settingsView.controller.manifest.version) || "")
                        readonly property bool fits: parent.height - categoryGrid.height - Style.space(36) >= implicitHeight
                        anchors.left: parent.left
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        anchors.leftMargin: Style.space(24)
                        anchors.rightMargin: Style.space(18)
                        anchors.bottomMargin: Style.space(18)
                        visible: !settingsDialog.narrow
                        enabled: fits
                        opacity: fits ? 1 : 0
                        spacing: Style.spacing.xs

                        Text {
                            Layout.fillWidth: true
                            Layout.bottomMargin: Style.spacing.xs
                            visible: aboutLinks.version !== ""
                            text: settingsView.tr("settings.about.version").arg(aboutLinks.version)
                            textFormat: Text.PlainText
                            elide: Text.ElideRight
                            color: Commons.Color.menu.text
                            opacity: 0.5
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.caption
                            font.bold: true
                        }

                        SettingsLink {
                            id: githubLink
                            text: settingsView.tr("settings.about.star")
                            url: "https://github.com/kristofferR/omarchy-expose"
                        }

                        SettingsLink {
                            id: marketplaceLink
                            text: settingsView.tr("settings.about.heart")
                            url: "https://plugins.omarchy.org/plugin.html?id=expose.window-overview"
                        }

                        SettingsLink {
                            id: sponsorLink
                            text: settingsView.tr("settings.about.sponsor")
                            url: "https://github.com/sponsors/kristofferR"
                        }
                    }

                    ThemeDivider {
                        anchors.right: parent.right
                        anchors.bottom: parent.bottom
                        vertical: !settingsDialog.narrow
                        width: vertical ? implicitWidth : parent.width
                        height: vertical ? parent.height : implicitHeight
                    }
                }

                Item {
                    id: settingsCategoryContent
                    Layout.fillWidth: true
                    Layout.fillHeight: true
                    clip: true

                    SettingsPage {
                        categoryIndex: 0
                        title: settingsView.tr("settings.section.backdropAndBottomText")

                        SettingRow {
                            label: settingsView.tr("settings.background")
                            description: settingsView.tr("settings.background.description")

                            SettingChoices {
                                id: backgroundModeChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.backgroundMode
                                options: settingsView.translatedOptions("backgroundMode", SettingsSchema.options("backgroundMode"))
                                onChosen: function (value) { settingsView.controller.setSetting("backgroundMode", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.backgroundBlur")
                            description: settingsView.tr("settings.backgroundBlur.description")

                            SettingSlider {
                                id: backgroundBlurSlider
                                Layout.fillWidth: true
                                from: SettingsSchema.spec("backgroundBlur").min
                                to: SettingsSchema.spec("backgroundBlur").max
                                value: settingsView.controller.effectiveBackgroundBlur
                                suffix: " px"
                                onEdited: function (value) { settingsView.controller.backgroundBlurPreview = value; }
                                onCommitted: function (value) {
                                    settingsView.controller.backgroundBlurPreview = Math.round(value);
                                    settingsView.controller.setSetting("backgroundBlur", value);
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.backgroundDim")
                            description: settingsView.tr("settings.backgroundDim.description")

                            SettingSlider {
                                id: backgroundDimSlider
                                Layout.fillWidth: true
                                from: SettingsSchema.spec("backgroundDim").min
                                to: SettingsSchema.spec("backgroundDim").max
                                value: settingsView.controller.effectiveBackgroundDim
                                suffix: "%"
                                onEdited: function (value) { settingsView.controller.backgroundDimPreview = value; }
                                onCommitted: function (value) {
                                    settingsView.controller.backgroundDimPreview = Math.round(value);
                                    settingsView.controller.setSetting("backgroundDim", value);
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.bottomText")
                            description: settingsView.tr("settings.bottomText.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: bottomTextToggle
                                checked: settingsView.controller.showFooter
                                onToggled: function (checked) {
                                    if (checked)
                                        settingsView.controller.setSetting("showFooter", true);
                                    else
                                        settingsView.controller.requestFooterHide();
                                }
                            }
                        }
                    }

                    SettingsPage {
                        categoryIndex: 1
                        title: settingsView.tr("settings.section.previewsAndActivation")

                        SettingRow {
                            label: settingsView.tr("settings.livePreviews")
                            description: settingsView.tr("settings.livePreviews.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: livePreviewsToggle
                                checked: settingsView.controller.livePreviews
                                onToggled: function (checked) { settingsView.controller.setSetting("livePreviews", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.selectionHighlight")
                            description: settingsView.tr("settings.selectionHighlight.description")

                            SettingChoices {
                                id: selectionStyleChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.selectionStyle
                                options: settingsView.translatedOptions("selectionStyle", SettingsSchema.options("selectionStyle"))
                                onChosen: function (value) { settingsView.controller.setSetting("selectionStyle", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.quickLookPosition")
                            description: settingsView.tr("settings.quickLookPosition.description")

                            SettingChoices {
                                id: previewPlacementChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.previewPlacement
                                options: settingsView.translatedOptions("previewPlacement", SettingsSchema.options("previewPlacement"))
                                onChosen: function (value) { settingsView.controller.setSetting("previewPlacement", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.movePointerToWindow")
                            description: settingsView.tr("settings.movePointerToWindow.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: movePointerToggle
                                checked: settingsView.controller.moveCursorToWindow
                                onToggled: function (checked) { settingsView.controller.setSetting("moveCursorToWindow", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.minimizeUnselectedFloats")
                            description: settingsView.tr("settings.minimizeUnselectedFloats.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: minimizeFloatingToggle
                                checked: settingsView.controller.minimizeFloatingOnTiledActivation
                                onToggled: function (checked) { settingsView.controller.setSetting("minimizeFloatingOnTiledActivation", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.closeButton")
                            description: settingsView.tr("settings.closeButton.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: closeButtonToggle
                                checked: settingsView.controller.closeButton
                                onToggled: function (checked) { settingsView.controller.setSetting("closeButton", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.closeButtonSide")
                            description: settingsView.tr("settings.closeButtonSide.description")
                            enabled: settingsView.controller.closeButton

                            SettingChoices {
                                id: closeButtonSideChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.closeButtonSide
                                options: settingsView.translatedOptions("closeButtonSide", SettingsSchema.options("closeButtonSide"))
                                onChosen: function (value) { settingsView.controller.setSetting("closeButtonSide", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.reorderByDragging")
                            description: settingsView.tr("settings.reorderByDragging.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: reorderWindowsToggle
                                checked: settingsView.controller.reorderWindows
                                onToggled: function (checked) { settingsView.controller.setSetting("reorderWindows", checked); }
                            }
                        }
                    }

                    SettingsPage {
                        categoryIndex: 2
                        title: settingsView.tr("settings.section.titlesAndWorkspaceNames")

                        SettingRow {
                            label: settingsView.tr("settings.windowLabels")
                            description: settingsView.tr("settings.windowLabels.description")

                            SettingChoices {
                                id: windowFooterChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.windowFooterStyle
                                spacing: Style.spacing.md
                                options: settingsView.translatedOptions("windowFooterStyle", SettingsSchema.options("windowFooterStyle"))
                                onChosen: function (value) { settingsView.controller.setSetting("windowFooterStyle", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.workspaceNames")
                            description: settingsView.tr("settings.workspaceNames.description")

                            SettingChoices {
                                id: workspaceLabelStyleChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.workspaceLabelStyle
                                options: settingsView.translatedOptions("workspaceLabelStyle", SettingsSchema.options("workspaceLabelStyle"))
                                onChosen: function (value) { settingsView.controller.setSetting("workspaceLabelStyle", value); }
                            }
                        }
                    }

                    SettingsPage {
                        categoryIndex: 3
                        title: settingsView.tr("settings.section.whichWindowsYouSee")

                        SettingRow {
                            label: settingsView.tr("settings.openWith")
                            description: settingsView.tr("settings.openWith.description")

                            SettingChoices {
                                id: initialWorkspaceScopeChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.initialWorkspaceScope
                                options: settingsView.translatedOptions("initialWorkspaceScope", SettingsSchema.options("initialWorkspaceScope"))
                                onChosen: function (value) { settingsView.controller.setSetting("initialWorkspaceScope", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.windowsToInclude")
                            description: settingsView.tr("settings.windowsToInclude.description")
                            stacked: true

                            DisplayModeChoices {
                                id: displayModeChoicesControl
                                Layout.fillWidth: true
                                value: settingsView.controller.multiMonitorMode
                                onChosen: function (value) { settingsView.controller.setSetting("multiMonitorMode", value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.specialWorkspaces")
                            description: settingsView.tr("settings.specialWorkspaces.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: specialWorkspacesToggle
                                checked: settingsView.controller.specialWorkspaces
                                onToggled: function (checked) { settingsView.controller.setSetting("specialWorkspaces", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.workspaceStrip")
                            description: settingsView.tr("settings.workspaceStrip.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: workspaceStripToggle
                                checked: settingsView.controller.workspaceStrip
                                onToggled: function (checked) { settingsView.controller.setSetting("workspaceStrip", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.dragWindowsToWorkspaces")
                            description: settingsView.tr("settings.dragWindowsToWorkspaces.description")
                            enabled: settingsView.controller.workspaceStrip

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: workspaceDragToggle
                                checked: settingsView.controller.workspaceDrag
                                onToggled: function (checked) { settingsView.controller.setSetting("workspaceDrag", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.appIconsInTheStrip")
                            description: settingsView.tr("settings.appIconsInTheStrip.description")
                            enabled: settingsView.controller.workspaceStrip

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: workspaceStripIconsToggle
                                checked: settingsView.controller.workspaceStripIcons
                                onToggled: function (checked) { settingsView.controller.setSetting("workspaceStripIcons", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.alwaysShowWorkspaces")
                            description: settingsView.tr("settings.alwaysShowWorkspaces.description")
                            enabled: settingsView.controller.workspaceStrip

                            SettingSlider {
                                id: workspaceStripMinimumSlider
                                Layout.fillWidth: true
                                from: SettingsSchema.spec("workspaceStripMinimum").min
                                to: SettingsSchema.spec("workspaceStripMinimum").max
                                property int preview: -1
                                value: preview >= 0 ? preview : settingsView.controller.workspaceStripMinimum
                                onEdited: function (value) { preview = value; }
                                onCanceled: preview = -1
                                onCommitted: function (value) {
                                    settingsView.controller.setSetting("workspaceStripMinimum", value);
                                    preview = -1;
                                }
                            }
                        }
                    }

                    SettingsPage {
                        categoryIndex: 4
                        title: settingsView.tr("settings.section.activateFromACornerOrAGesture")

                        SettingRow {
                            label: settingsView.tr("settings.enableHotCorners")
                            description: settingsView.tr("settings.enableHotCorners.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: hotCornerToggle
                                checked: settingsView.controller.hotCornerEnabled
                                onToggled: function (checked) { settingsView.controller.setSetting("hotCornerEnabled", checked); }
                            }
                        }

                        // The four corners form one compact group, with a note while Desktop is used.
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: settingsDialog.narrow ? Style.spacing.lg : Style.spacing.sm
                            enabled: settingsView.controller.hotCornerEnabled
                            opacity: enabled ? 1 : 0.45

                            SettingsDivider { Layout.fillWidth: true }

                            CornerRow {
                                Layout.topMargin: Style.spacing.sm
                                label: settingsView.tr("settings.hotCorners.topLeft")
                                position: "top-left"

                                SettingDropdown {
                                    id: hotCornerTopLeftAction
                                    Layout.fillWidth: settingsDialog.narrow
                                    Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
                                    value: settingsView.controller.hotCornerActions["top-left"]
                                    options: settingsView.translatedOptions("cornerAction", SettingsSchema.cornerActionOptions())
                                    onChosen: function (value) { settingsView.controller.setHotCornerAction("top-left", value); }
                                }

                                SettingCommandField {
                                    id: hotCornerTopLeftCommand
                                    Layout.fillWidth: true
                                    position: "top-left"
                                    visible: settingsView.controller.hotCornerActions["top-left"] === "command"
                                }
                            }

                            CornerRow {
                                label: settingsView.tr("settings.hotCorners.topRight")
                                position: "top-right"

                                SettingDropdown {
                                    id: hotCornerTopRightAction
                                    Layout.fillWidth: settingsDialog.narrow
                                    Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
                                    value: settingsView.controller.hotCornerActions["top-right"]
                                    options: settingsView.translatedOptions("cornerAction", SettingsSchema.cornerActionOptions())
                                    onChosen: function (value) { settingsView.controller.setHotCornerAction("top-right", value); }
                                }

                                SettingCommandField {
                                    id: hotCornerTopRightCommand
                                    Layout.fillWidth: true
                                    position: "top-right"
                                    visible: settingsView.controller.hotCornerActions["top-right"] === "command"
                                }
                            }

                            CornerRow {
                                label: settingsView.tr("settings.hotCorners.bottomLeft")
                                position: "bottom-left"

                                SettingDropdown {
                                    id: hotCornerBottomLeftAction
                                    Layout.fillWidth: settingsDialog.narrow
                                    Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
                                    value: settingsView.controller.hotCornerActions["bottom-left"]
                                    options: settingsView.translatedOptions("cornerAction", SettingsSchema.cornerActionOptions())
                                    onChosen: function (value) { settingsView.controller.setHotCornerAction("bottom-left", value); }
                                }

                                SettingCommandField {
                                    id: hotCornerBottomLeftCommand
                                    Layout.fillWidth: true
                                    position: "bottom-left"
                                    visible: settingsView.controller.hotCornerActions["bottom-left"] === "command"
                                }
                            }

                            CornerRow {
                                label: settingsView.tr("settings.hotCorners.bottomRight")
                                position: "bottom-right"

                                SettingDropdown {
                                    id: hotCornerBottomRightAction
                                    Layout.fillWidth: settingsDialog.narrow
                                    Layout.alignment: Qt.AlignLeft | Qt.AlignVCenter
                                    value: settingsView.controller.hotCornerActions["bottom-right"]
                                    options: settingsView.translatedOptions("cornerAction", SettingsSchema.cornerActionOptions())
                                    onChosen: function (value) { settingsView.controller.setHotCornerAction("bottom-right", value); }
                                }

                                SettingCommandField {
                                    id: hotCornerBottomRightCommand
                                    Layout.fillWidth: true
                                    position: "bottom-right"
                                    visible: settingsView.controller.hotCornerActions["bottom-right"] === "command"
                                }
                            }

                            Text {
                                Layout.fillWidth: true
                                Layout.topMargin: Style.spacing.xs
                                visible: settingsView.desktopCornerUsed
                                text: settingsView.tr("settings.hotCorners.desktopNote")
                                textFormat: Text.PlainText
                                color: Commons.Color.menu.text
                                opacity: 0.65
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                                wrapMode: Text.WordWrap
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.useOnAllDisplays")
                            description: settingsView.tr("settings.useOnAllDisplays.description")
                            enabled: settingsView.controller.hotCornerEnabled

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: hotCornerAllDisplaysToggle
                                checked: settingsView.controller.hotCornerAllDisplays
                                onToggled: function (checked) { settingsView.controller.setSetting("hotCornerAllDisplays", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.ignoreFullscreenWindows")
                            description: settingsView.tr("settings.ignoreFullscreenWindows.description")
                            enabled: settingsView.controller.hotCornerEnabled

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: hotCornerIgnoreFullscreenToggle
                                checked: settingsView.controller.hotCornerIgnoreFullscreen
                                onToggled: function (checked) { settingsView.controller.setSetting("hotCornerIgnoreFullscreen", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.activationDelay")
                            description: settingsView.tr("settings.activationDelay.description")
                            enabled: settingsView.controller.hotCornerEnabled

                            SettingSlider {
                                id: hotCornerDelaySlider
                                Layout.fillWidth: true
                                from: SettingsSchema.spec("hotCornerDelay").min
                                to: SettingsSchema.spec("hotCornerDelay").max
                                stepSize: 25
                                value: settingsView.controller.effectiveHotCornerDelay
                                suffix: " ms"
                                onEdited: function (value) { settingsView.controller.hotCornerDelayPreview = value; }
                                onCommitted: function (value) {
                                    settingsView.controller.hotCornerDelayPreview = settingsView.controller.setSetting("hotCornerDelay", value);
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.gestures")
                            description: settingsView.tr("settings.gestures.description")
                        }

                        ColumnLayout {
                            Layout.fillWidth: true
                            Layout.topMargin: Style.spacing.sm
                            spacing: Style.spacing.xs

                            GestureGridRow {
                                heading: true
                                GestureHeading { text: settingsView.tr("settings.gestures.threeFingers") }
                                GestureHeading { text: settingsView.tr("settings.gestures.fourFingers") }
                            }

                            Repeater {
                                id: gestureRows
                                model: Gestures.kinds

                                delegate: GestureActionRow {
                                    required property var modelData
                                    kind: modelData
                                }
                            }

                            Repeater {
                                id: gestureCommandRows
                                model: Gestures.slots

                                delegate: GestureCommandRow {
                                    required property string modelData
                                    slot: modelData
                                }
                            }
                        }

                        Text {
                            objectName: "omarchyGestureNote"
                            Layout.fillWidth: true
                            visible: settingsView.controller.omarchyGestures.length > 0
                            text: settingsView.tr("settings.gestures.omarchyNote")
                            textFormat: Text.PlainText
                            color: Commons.Color.menu.text
                            opacity: 0.65
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.caption
                            wrapMode: Text.WordWrap
                        }

                        SettingRow {
                            label: settingsView.tr("settings.swipeWorkspacesInOverview")
                            description: settingsView.tr("settings.swipeWorkspacesInOverview.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: swipeWorkspacesInOverviewToggle
                                checked: settingsView.controller.swipeWorkspacesInOverview
                                onToggled: function (checked) { settingsView.controller.setSetting("swipeWorkspacesInOverview", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.pauseWorkspaceSwipes")
                            description: settingsView.tr("settings.pauseWorkspaceSwipes.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: pauseWorkspaceSwipesToggle
                                checked: settingsView.controller.pauseWorkspaceSwipes
                                onToggled: function (checked) { settingsView.controller.setSetting("pauseWorkspaceSwipes", checked); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.workspaceSwipeSpeed")
                            description: settingsView.tr("settings.workspaceSwipeSpeed.description")
                            enabled: settingsView.controller.workspaceSwipeChosen

                            SettingSlider {
                                id: workspaceSwipeSpeedSlider
                                Layout.fillWidth: true
                                from: SettingsSchema.spec("workspaceSwipeSpeed").min
                                to: SettingsSchema.spec("workspaceSwipeSpeed").max
                                stepSize: 25
                                value: settingsView.controller.effectiveWorkspaceSwipeSpeed
                                suffix: " %"
                                onEdited: function (value) { settingsView.controller.workspaceSwipeSpeedPreview = value; }
                                onCommitted: function (value) {
                                    settingsView.controller.workspaceSwipeSpeedPreview = settingsView.controller.setSetting("workspaceSwipeSpeed", value);
                                }
                            }
                        }
                    }

                    SettingsPage {
                        categoryIndex: 5
                        title: settingsView.tr("settings.section.openingAndClosing")

                        DialogButton {
                            id: motionAnimateButton
                            Layout.alignment: Qt.AlignRight
                            label: settingsView.tr("settings.motion.previewAnimation")
                            onClicked: settingsView.controller.previewAnimation()
                        }

                        SettingRow {
                            label: settingsView.tr("settings.animationStyle")
                            description: Style.reduceMotion
                                ? settingsView.tr("settings.animationStyle.descriptionReducedMotion")
                                : settingsView.tr("settings.animationStyle.description")

                            SettingChoices {
                                id: animationStyleChoices
                                Layout.fillWidth: true
                                value: settingsView.controller.animationStyle
                                options: settingsView.translatedOptions("animationStyle", SettingsSchema.options("animationStyle"))
                                onChosen: function (value) {
                                    settingsView.controller.clearAnimationTimingPreview();
                                    settingsView.controller.setSetting("animationStyle", value);
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.sameOpeningAndClosing")
                            description: settingsView.tr("settings.sameOpeningAndClosing.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: animationSameSpeedToggle
                                checked: !settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate
                                onToggled: function (checked) {
                                    settingsView.controller.clearAnimationTimingPreview();
                                    settingsView.controller.setAnimationTimingSeparate(settingsView.controller.animationStyle, !checked);
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.slideEdge")
                            description: settingsView.tr("settings.slideEdge.description")
                            visible: settingsView.controller.animationStyle === "slide" && !settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate

                            SettingChoices {
                                id: slideDirectionChoices
                                Layout.fillWidth: true
                                value: String(settingsView.controller.slideDirection["in"])
                                options: settingsView.translatedOptions("slideDirection", settingsView.slideDirectionOptions)
                                onChosen: function (value) { settingsView.controller.setSlideDirection(value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.slideInFrom")
                            description: settingsView.tr("settings.slideInFrom.description")
                            visible: settingsView.controller.animationStyle === "slide" && settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate

                            SettingChoices {
                                id: slideDirectionInChoices
                                Layout.fillWidth: true
                                value: String(settingsView.controller.slideDirection["in"])
                                options: settingsView.translatedOptions("slideDirection", settingsView.slideDirectionOptions)
                                onChosen: function (value) { settingsView.controller.setSlideDirectionIn(value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.slideOutTo")
                            description: settingsView.tr("settings.slideOutTo.description")
                            visible: settingsView.controller.animationStyle === "slide" && settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate

                            SettingChoices {
                                id: slideDirectionOutChoices
                                Layout.fillWidth: true
                                value: String(settingsView.controller.slideDirection["out"])
                                options: settingsView.translatedOptions("slideDirection", settingsView.slideDirectionOptions)
                                onChosen: function (value) { settingsView.controller.setSlideDirectionOut(value); }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.duration")
                            description: settingsView.tr("settings.duration.description")
                            visible: !settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate

                            SettingSlider {
                                id: animationSpeedSlider
                                Layout.fillWidth: true
                                from: 100
                                to: 800
                                stepSize: 10
                                value: settingsView.controller.animationInDurationFor(settingsView.controller.animationStyle)
                                suffix: " ms"
                                onEdited: function (value) {
                                    settingsView.controller.animationDurationPreviewStyle = settingsView.controller.animationStyle;
                                    settingsView.controller.animationInDurationPreview = value;
                                    settingsView.controller.animationOutDurationPreview = value;
                                }
                                onCommitted: function (value) {
                                    var next = settingsView.controller.setAnimationDuration(settingsView.controller.animationStyle, value);
                                    settingsView.controller.animationDurationPreviewStyle = settingsView.controller.animationStyle;
                                    settingsView.controller.animationInDurationPreview = next;
                                    settingsView.controller.animationOutDurationPreview = next;
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.openingDuration")
                            description: settingsView.tr("settings.openingDuration.description")
                            visible: settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate

                            SettingSlider {
                                id: animationInSlider
                                Layout.fillWidth: true
                                from: 100
                                to: 800
                                stepSize: 10
                                value: settingsView.controller.animationInDurationFor(settingsView.controller.animationStyle)
                                suffix: " ms"
                                onEdited: function (value) {
                                    settingsView.controller.animationDurationPreviewStyle = settingsView.controller.animationStyle;
                                    settingsView.controller.animationInDurationPreview = value;
                                }
                                onCommitted: function (value) {
                                    var next = settingsView.controller.setAnimationDurationIn(settingsView.controller.animationStyle, value);
                                    settingsView.controller.animationDurationPreviewStyle = settingsView.controller.animationStyle;
                                    settingsView.controller.animationInDurationPreview = next;
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.closingDuration")
                            description: settingsView.tr("settings.closingDuration.description")
                            visible: settingsView.controller.animationTimingFor(settingsView.controller.animationStyle).separate

                            SettingSlider {
                                id: animationOutSlider
                                Layout.fillWidth: true
                                from: 100
                                to: 800
                                stepSize: 10
                                value: settingsView.controller.animationOutDurationFor(settingsView.controller.animationStyle)
                                suffix: " ms"
                                onEdited: function (value) {
                                    settingsView.controller.animationDurationPreviewStyle = settingsView.controller.animationStyle;
                                    settingsView.controller.animationOutDurationPreview = value;
                                }
                                onCommitted: function (value) {
                                    var next = settingsView.controller.setAnimationDurationOut(settingsView.controller.animationStyle, value);
                                    settingsView.controller.animationDurationPreviewStyle = settingsView.controller.animationStyle;
                                    settingsView.controller.animationOutDurationPreview = next;
                                }
                            }
                        }

                        SettingRow {
                            label: settingsView.tr("settings.gestureFollowsFingers")
                            description: settingsView.tr("settings.gestureFollowsFingers.description")

                            Item { Layout.fillWidth: true }

                            SettingToggle {
                                id: gestureFollowsFingersToggle
                                checked: settingsView.controller.gestureFollowsFingers
                                onToggled: function (checked) { settingsView.controller.setSetting("gestureFollowsFingers", checked); }
                            }
                        }
                    }
                }
            }

            SettingsDivider { Layout.fillWidth: true }

            Item {
                Layout.fillWidth: true
                Layout.preferredHeight: Style.space(44)

                RowLayout {
                    anchors.fill: parent
                    anchors.leftMargin: Style.space(24)
                    anchors.rightMargin: Style.space(24)
                    spacing: Style.spacing.lg

                    Text {
                        text: settingsView.tr("settings.savesImmediately")
                        textFormat: Text.PlainText
                        color: Commons.Color.menu.text
                        opacity: 0.45
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                    }

                    Item { Layout.fillWidth: true }

                    Text {
                        visible: !settingsDialog.narrow
                        text: settingsView.tr("settings.footerKeysHint")
                        textFormat: Text.PlainText
                        color: Commons.Color.menu.text
                        opacity: 0.45
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                    }
                }
            }
        }
    }
    Item {
        id: footerHideConfirmationLayer
        anchors.fill: parent
        visible: settingsView.controller.footerHideConfirmationOpen
        z: 10
        onVisibleChanged: {
            if (visible && settingsView.hostWindow.acceptsKeyboard)
                Qt.callLater(function () {
                    if (footerHideConfirmationLayer.visible)
                        footerHideAcknowledgement.forceActiveFocus();
                });
            else if (!visible && settingsView.controller.settingsOpen && settingsView.hostWindow.acceptsKeyboard)
                Qt.callLater(function () {
                    if (!settingsView.visible || footerHideConfirmationLayer.visible)
                        return;
                    if (settingsView.controller.settingsCategoryIndex === 0
                            && bottomTextToggle.visible && bottomTextToggle.enabled)
                        bottomTextToggle.forceActiveFocus();
                    else
                        settingsView.focusSettingsCategory();
                });
        }

        MouseArea {
            anchors.fill: parent
            onClicked: settingsView.controller.closeFooterHideConfirmation()
        }

        Rectangle {
            anchors.fill: parent
            color: Commons.Color.menu.scrim
        }

        Ui.BorderSurface {
            id: footerHideDialog
            anchors.centerIn: parent
            width: Math.min(Style.space(560), parent.width - Style.space(80))
            height: Math.min(parent.height - Style.space(80), footerHideContent.implicitHeight + Style.space(56))
            radius: Style.cornerRadius
            color: Commons.Color.menu.background
            borderSpec: Border.surfaceSpec("menu", "border", Commons.Color.foreground, Style.normalBorderWidth)

            MouseArea {
                anchors.fill: parent
                onClicked: function (mouse) { mouse.accepted = true; }
            }

            ColumnLayout {
                id: footerHideContent
                anchors.fill: parent
                anchors.margins: Style.space(28)
                spacing: Style.spacing.lg

                Text {
                    Layout.fillWidth: true
                    text: settingsView.tr("settings.hideFooter.question")
                    textFormat: Text.PlainText
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.heading
                    font.bold: true
                }

                Text {
                    Layout.fillWidth: true
                    text: settingsView.tr("settings.hideFooter.body")
                    textFormat: Text.PlainText
                    wrapMode: Text.WordWrap
                    color: Commons.Color.menu.text
                    font.family: Style.font.menuFamily
                    font.pixelSize: Style.font.body
                }

                ThemedControl {
                    Layout.fillWidth: true
                    Layout.preferredHeight: recoveryText.implicitHeight + Style.space(24)

                    Text {
                        id: recoveryText
                        anchors.fill: parent
                        anchors.margins: Style.space(12)
                        text: settingsView.tr("settings.hideFooter.restore")
                        textFormat: Text.PlainText
                        wrapMode: Text.WordWrap
                        color: Commons.Color.menu.text
                        opacity: 0.72
                        font.family: Style.font.menuFamily
                        font.pixelSize: Style.font.caption
                    }
                }

                Item {
                    id: footerHideAcknowledgement
                    Layout.fillWidth: true
                    Layout.preferredHeight: Math.max(Style.space(40), acknowledgementText.implicitHeight)
                    activeFocusOnTab: true

                    Keys.onPressed: function (event) {
                        if (settingsView.controller.handleSettingsNavigation(event))
                            return;
                        if (event.key !== Qt.Key_Space && event.key !== Qt.Key_Return && event.key !== Qt.Key_Enter) {
                            event.accepted = false;
                            return;
                        }
                        settingsView.controller.footerHideAcknowledged = !settingsView.controller.footerHideAcknowledged;
                        event.accepted = true;
                    }

                    RowLayout {
                        id: acknowledgementRow
                        anchors.fill: parent
                        spacing: Style.spacing.md

                        ThemedControl {
                            id: acknowledgementBox
                            Layout.preferredWidth: Style.space(18)
                            Layout.preferredHeight: Style.space(18)
                            selected: settingsView.controller.footerHideAcknowledged
                            focused: footerHideAcknowledgement.activeFocus

                            Text {
                                anchors.centerIn: parent
                                visible: settingsView.controller.footerHideAcknowledged
                                text: "✓"
                                textFormat: Text.PlainText
                                color: acknowledgementBox.stateColor
                                font.family: Style.font.menuFamily
                                font.pixelSize: Style.font.caption
                                font.bold: true
                            }
                        }

                        Text {
                            id: acknowledgementText
                            Layout.fillWidth: true
                            text: settingsView.tr("settings.hideFooter.acknowledge")
                            textFormat: Text.PlainText
                            wrapMode: Text.WordWrap
                            color: Commons.Color.menu.text
                            font.family: Style.font.menuFamily
                            font.pixelSize: Style.font.bodySmall
                        }
                    }

                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onPressed: footerHideAcknowledgement.forceActiveFocus()
                        onClicked: settingsView.controller.footerHideAcknowledged = !settingsView.controller.footerHideAcknowledged
                    }
                }

                RowLayout {
                    Layout.fillWidth: true
                    Layout.topMargin: Style.spacing.sm
                    spacing: Style.spacing.md

                    Item { Layout.fillWidth: true }

                    DialogButton {
                        id: footerHideCancelButton
                        label: settingsView.tr("settings.hideFooter.cancel")
                        onClicked: settingsView.controller.closeFooterHideConfirmation()
                    }

                    DialogButton {
                        id: footerHideConfirmButton
                        label: settingsView.tr("settings.hideFooter.confirm")
                        destructive: true
                        enabled: settingsView.controller.footerHideAcknowledged
                        onClicked: settingsView.controller.confirmFooterHide()
                    }
                }
            }
        }
    }
}
