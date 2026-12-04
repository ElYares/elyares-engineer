// «Más»: el resto de los paneles en una cuadrícula, para que las pestañas de arriba queden limpias.
import QtQuick

Item {
    id: root
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    signal pick(string key)

    readonly property var options: [
        { k: "flows", t: "Flujos", n: "Workflows de agentes" }, { k: "projects", t: "Proyectos", n: "Empieza un chat en uno" },
        { k: "git", t: "Git", n: "Ramas y pasos del flujo" }, { k: "usage", t: "Consumo", n: "Tu plan de Claude" },
        { k: "spotify", t: "Spotify", n: "Qué suena" }, { k: "containers", t: "Docker", n: "Lo que corre en DevHerd" },
        { k: "servers", t: "SSH", n: "Servidores de ~/.ssh/config" }]

    Grid {
        width: parent.width; columns: 3; spacing: 6
        Repeater {
            model: root.options
            delegate: Rectangle {
                width: (root.width - 12) / 3; height: 38; radius: 10
                color: hit.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.14) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.07)
                Column {
                    anchors.verticalCenter: parent.verticalCenter; x: 10; width: parent.width - 20
                    Text { text: modelData.t; color: root.fg; font.pixelSize: 13; font.bold: true; width: parent.width; elide: Text.ElideRight }
                    Text { text: modelData.n; color: root.fg; opacity: 0.55; font.pixelSize: 10; width: parent.width; elide: Text.ElideRight }
                }
                MouseArea { id: hit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.pick(modelData.k) }
            }
        }
    }
}
