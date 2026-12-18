// The name of the app in front, in bold, left of its menus. Its own menu has Minimise and Quit.
pragma ComponentBehavior: Bound

import QtQuick
import QtQuick.Layouts
import org.kde.plasma.plasmoid
import org.kde.plasma.core as PlasmaCore
import org.kde.plasma.components as PlasmaComponents
import org.kde.plasma.extras as PlasmaExtras
import org.kde.taskmanager as TaskManager

PlasmoidItem {
    id: root
    readonly property bool hasApp: tasks.activeTask.valid
    property string app: i18n("Desktop")

    function refresh(): void {
        app = hasApp ? (tasks.data(tasks.activeTask, TaskManager.AbstractTasksModel.AppName)
                        || tasks.data(tasks.activeTask, Qt.DisplayRole) || "") : i18n("Desktop");
    }

    preferredRepresentation: fullRepresentation
    toolTipMainText: app

    TaskManager.TasksModel {
        id: tasks
        groupMode: TaskManager.TasksModel.GroupDisabled
        onActiveTaskChanged: root.refresh()
        onDataChanged: root.refresh()
        Component.onCompleted: root.refresh()
    }

    fullRepresentation: PlasmaComponents.ToolButton {
        id: button
        Layout.fillHeight: true
        Layout.minimumWidth: implicitWidth
        Layout.maximumWidth: implicitWidth
        text: root.app
        font.bold: true
        Accessible.name: root.app
        Accessible.description: i18n("App menu")
        onClicked: if (root.hasApp) menu.openRelative()
        Keys.onMenuPressed: clicked()

        PlasmaExtras.Menu {
            id: menu
            visualParent: button
            placement: PlasmaExtras.Menu.BottomPosedLeftAlignedPopup
            PlasmaExtras.MenuItem {
                text: i18n("Minimise %1", root.app)
                onClicked: tasks.requestToggleMinimized(tasks.activeTask)
            }
            PlasmaExtras.MenuItem {
                text: i18n("Quit %1", root.app)
                onClicked: tasks.requestClose(tasks.activeTask)
            }
        }
    }
}
