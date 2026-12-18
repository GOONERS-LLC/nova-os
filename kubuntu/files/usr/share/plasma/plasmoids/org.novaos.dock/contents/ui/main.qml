// The Nova OS dock: kept apps, then open ones, then the Bin, on a rounded plate. Icons near the pointer,
// or the one the keyboard is on, grow. Every icon is a button that Linda reads, with its state.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.extras as PlasmaExtras
import org.kde.kirigami as Kirigami
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root

    readonly property int iconSize: Plasmoid.configuration.iconSize
    readonly property int largest: Plasmoid.configuration.magnify ? Math.round(iconSize * 1.35) : iconSize
    readonly property int gap: 8
    readonly property int edge: 5
    property bool ready: false      // the kept apps are loaded

    preferredRepresentation: fullRepresentation
    Plasmoid.backgroundHints: PlasmaCore.Types.NoBackground

    TaskManager.VirtualDesktopInfo { id: desktops }
    TaskManager.ActivityInfo { id: activities }

    TaskManager.TasksModel {
        id: tasks
        virtualDesktop: desktops.currentDesktop
        activity: activities.currentActivity
        filterByVirtualDesktop: false
        filterByActivity: true
        groupMode: TaskManager.TasksModel.GroupApplications
        groupingWindowTasksThreshold: -1
        sortMode: TaskManager.TasksModel.SortManual
        separateLaunchers: true
        launchInPlace: true
        hideActivatedLaunchers: true
        onLauncherListChanged: Plasmoid.configuration.launchers = launcherList
        Component.onCompleted: {
            launcherList = Plasmoid.configuration.launchers;
            root.ready = true;
        }
    }

    fullRepresentation: Item {
        id: dock

        Layout.minimumWidth: plate.width + root.edge * 2
        Layout.preferredWidth: Layout.minimumWidth
        Layout.maximumWidth: Layout.minimumWidth
        Layout.fillHeight: true

        Rectangle {
            id: plate
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: parent.bottom
            anchors.bottomMargin: root.edge
            width: row.width + 20
            height: root.iconSize + 18
            radius: 20
            color: Qt.rgba(0.13, 0.13, 0.16, 0.72)
            border.width: 1
            border.color: Qt.rgba(1, 1, 1, 0.22)
        }

        // A tooltip area keeps the pointer to itself, so the icons report it too.
        HoverHandler { id: pointer }
        property Item over: null
        property real overX: 0

        Row {
            id: row
            anchors.horizontalCenter: parent.horizontalCenter
            anchors.bottom: plate.bottom
            anchors.bottomMargin: 10
            spacing: root.gap

            Repeater { id: icons; model: root.ready ? tasks : null; delegate: TaskIcon {} }

            Rectangle {
                width: 1
                height: root.iconSize
                anchors.bottom: parent.bottom
                color: Qt.rgba(1, 1, 1, 0.25)
                Accessible.ignored: true
            }

            DockIcon {
                id: bin
                slot: icons.count
                source: "user-trash"
                tile: false
                title: i18n("Bin")
                onTriggered: Qt.openUrlExternally("trash:/")
            }
        }

        // Left and Right go round all icons, whatever made them.
        function step(from: Item, by: int): void {
            const all = [];
            for (let i = 0; i < icons.count; ++i) {
                if (icons.itemAt(i)?.visible) {
                    all.push(icons.itemAt(i));
                }
            }
            all.push(bin);
            all[(all.indexOf(from) + by + all.length) % all.length].forceActiveFocus(Qt.TabFocusReason);
        }

        component DockIcon: Item {
            id: icon
            property alias source: picture.source
            property string title
            property string state_
            property bool open: false
            property bool tile: true
            required property int slot      // its place, counted from the left
            signal triggered()
            signal menuWanted()

            readonly property real near: {
                if (!Plasmoid.configuration.magnify) {
                    return 0;
                }
                if (activeFocus) {
                    return 1;
                }
                if (!pointer.hovered && !dock.over) {
                    return 0;
                }
                // Measured from where the icon sits when nothing is large, so growing does not feed back.
                const line = (slot === icons.count ? 1 : -1) * (1 + root.gap) / 2;     // the line before the Bin
                const centre = dock.width / 2 + (slot - icons.count / 2) * (root.iconSize + root.gap) + line;
                const x = dock.over ? dock.overX : pointer.point.position.x;
                const far = Math.abs(x - centre) / (root.iconSize * 2.2);
                return far >= 1 ? 0 : (Math.cos(far * Math.PI) + 1) / 2;
            }
            property real size: root.iconSize + (root.largest - root.iconSize) * near
            Behavior on size { NumberAnimation { duration: Kirigami.Units.shortDuration; easing.type: Easing.OutQuad } }

            width: size
            height: size
            anchors.bottom: parent?.bottom
            activeFocusOnTab: true

            Accessible.role: Accessible.Button
            Accessible.name: title
            Accessible.description: state_
            Accessible.focusable: true
            Accessible.onPressAction: triggered()

            Keys.onReturnPressed: triggered()
            Keys.onEnterPressed: triggered()
            Keys.onSpacePressed: triggered()
            Keys.onMenuPressed: menuWanted()
            Keys.onLeftPressed: dock.step(icon, -1)
            Keys.onRightPressed: dock.step(icon, 1)
            Keys.onPressed: event => {
                if (event.key === Qt.Key_F10 && event.modifiers & Qt.ShiftModifier) {
                    menuWanted();
                    event.accepted = true;
                }
            }

            Rectangle {
                anchors.fill: parent
                visible: icon.tile
                radius: width * 0.235
                gradient: Gradient {
                    GradientStop { position: 0; color: "#fdfdfe" }
                    GradientStop { position: 1; color: "#d9dbe2" }
                }
            }
            Kirigami.Icon {
                id: picture
                anchors.centerIn: parent
                width: Math.round(parent.width * (icon.tile ? 0.78 : 0.96))
                height: width
                active: tap.pressed
            }
            Rectangle {     // where the keyboard is
                anchors.fill: parent
                anchors.margins: -4
                visible: icon.activeFocus
                color: "transparent"
                radius: width * 0.26
                border.width: 3
                border.color: Kirigami.Theme.highlightColor
            }
            Rectangle {     // open
                visible: icon.open
                width: 5
                height: 5
                radius: 2.5
                color: "white"
                anchors.horizontalCenter: parent.horizontalCenter
                anchors.top: parent.bottom
                anchors.topMargin: 2
            }
            TapHandler { id: tap; onTapped: icon.triggered() }
            TapHandler { acceptedButtons: Qt.RightButton; onTapped: icon.menuWanted() }
            PlasmaCore.ToolTipArea {
                anchors.fill: parent
                mainText: icon.title
                subText: icon.state_
                HoverHandler {
                    onHoveredChanged: {
                        if (hovered) {
                            dock.over = icon;
                        } else if (dock.over === icon) {
                            dock.over = null;
                        }
                    }
                    onPointChanged: {
                        if (hovered) {
                            dock.overX = dock.mapFromItem(null, point.scenePosition.x, 0).x;
                        }
                    }
                }
            }
        }

        component TaskIcon: DockIcon {
            id: task
            required property int index
            required property var model
            slot: index
            function at(): var { return tasks.makeModelIndex(index); }

            source: model.decoration
            visible: !model.SkipTaskbar
            open: !model.IsLauncher
            title: model.AppName || model.display
            state_: {
                if (model.IsLauncher) {
                    return "";
                }
                if (model.IsStartup) {
                    return i18n("Starting");
                }
                const what = model.IsGroupParent ? i18np("%1 window", "%1 windows", model.ChildCount) : model.display;
                const how = model.IsDemandingAttention ? i18n("wants your attention")
                    : model.IsActive ? i18n("active") : model.IsMinimized ? i18n("minimised") : i18n("open");
                return how + ", " + what;
            }
            onTriggered: {
                if (model.IsGroupParent) {
                    // The next window of the app each time, as with the macOS key for windows.
                    let next = 0;
                    for (let i = 0; i < model.ChildCount; ++i) {
                        if (tasks.data(tasks.makeModelIndex(index, i), TaskManager.AbstractTasksModel.IsActive)) {
                            next = (i + 1) % model.ChildCount;
                        }
                    }
                    tasks.requestActivate(tasks.makeModelIndex(index, next));
                } else if (model.IsActive && model.IsMinimizable) {
                    tasks.requestToggleMinimized(at());
                } else {
                    tasks.requestActivate(at());
                }
            }
            onMenuWanted: menu.openRelative()

            PlasmaExtras.Menu {
                id: menu
                visualParent: task
                placement: PlasmaExtras.Menu.TopPosedLeftAlignedPopup
                readonly property bool kept: tasks.launcherPosition(task.model.LauncherUrlWithoutIcon) !== -1

                PlasmaExtras.MenuItem {
                    text: task.model.IsLauncher ? i18n("Open") : i18n("New Window")
                    icon: "window-new"
                    visible: task.model.IsLauncher || task.model.CanLaunchNewInstance
                    onClicked: tasks.requestNewInstance(task.at())
                }
                PlasmaExtras.MenuItem {
                    text: menu.kept ? i18n("Remove from Dock") : i18n("Keep in Dock")
                    icon: menu.kept ? "list-remove" : "list-add"
                    visible: task.model.HasLauncher || task.model.IsLauncher || task.model.LauncherUrlWithoutIcon != ""
                    onClicked: menu.kept ? tasks.requestRemoveLauncher(task.model.LauncherUrlWithoutIcon)
                                         : tasks.requestAddLauncher(task.model.LauncherUrlWithoutIcon)
                }
                PlasmaExtras.MenuItem {
                    text: i18n("Minimise")
                    icon: "window-minimize"
                    visible: !task.model.IsLauncher && task.model.IsMinimizable && !task.model.IsMinimized
                    onClicked: tasks.requestToggleMinimized(task.at())
                }
                PlasmaExtras.MenuItem {
                    text: i18n("Quit")
                    icon: "application-exit"
                    visible: !task.model.IsLauncher && task.model.IsClosable
                    onClicked: tasks.requestClose(task.at())
                }
            }
        }
    }
}
