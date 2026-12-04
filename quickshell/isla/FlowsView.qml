// Los workflows: la lista de los guardados con «Ejecutar», y cómo va el que corre.
import QtQuick

Item {
    id: root
    property var flows: ({})                // snap.panels.flows: { list: [{name, steps}], run: {name, status, running, steps: [...]} }
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    property color bg: "#161a20"
    signal run(string name)
    signal stop()

    readonly property var list: flows && flows.list ? flows.list : []
    readonly property var current: flows && flows.run ? flows.run : null
    function stateColor(s) { return s === "ok" ? "#35d07f" : s === "bad" ? "#ff4d5e" : s === "run" ? "#ffd23f" : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.25) }

    Column {
        width: parent.width; spacing: 6
        Row {                                                   // el que corre (o corrió)
            visible: !!root.current; spacing: 8
            Text { color: root.fg; font.pixelSize: 13; font.bold: true; text: root.current ? root.current.name : "" }
            Text { color: root.fg; opacity: 0.7; font.pixelSize: 12; text: root.current ? root.current.status : "" }
            Rectangle {
                visible: root.current && root.current.running
                width: 52; height: 18; radius: 9; color: "#ff4d5e"
                Text { anchors.centerIn: parent; text: "Parar"; color: "white"; font.pixelSize: 11; font.bold: true }
                MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: root.stop() }
            }
        }
        Flow {
            visible: !!root.current; width: parent.width; spacing: 6
            Repeater {
                model: root.current ? root.current.steps : []
                delegate: Rectangle {
                    width: stepLabel.width + 26; height: 20; radius: 10; color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.07)
                    Rectangle { x: 7; y: 7; width: 6; height: 6; radius: 3; color: root.stateColor(modelData.state) }
                    Text { id: stepLabel; x: 18; anchors.verticalCenter: parent.verticalCenter; color: root.fg; font.pixelSize: 11
                           text: modelData.agent.replace("elyares-", "") + (modelData.secs ? "  " + modelData.secs + " s" : "") }
                }
            }
        }
        Text { visible: !root.list.length; color: root.fg; opacity: 0.6; font.pixelSize: 13
               text: "No hay workflows guardados: créalos en la ventana de la isla" }
        Repeater {
            model: root.list
            delegate: Rectangle {
                width: root.width; height: 30; radius: 10; color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.06)
                Text { x: 12; anchors.verticalCenter: parent.verticalCenter; width: parent.width - 110; elide: Text.ElideRight
                       color: root.fg; font.pixelSize: 13; text: modelData.name + "  ·  " + modelData.steps + (modelData.steps === 1 ? " paso" : " pasos") }
                Rectangle {
                    anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                    width: 76; height: 22; radius: 11; color: root.accent
                    opacity: root.current && root.current.running ? 0.4 : 1
                    Text { anchors.centerIn: parent; text: "Ejecutar"; color: root.bg; font.pixelSize: 12; font.bold: true }
                    MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor
                                enabled: !(root.current && root.current.running); onClicked: root.run(modelData.name) }
                }
            }
        }
    }
}
