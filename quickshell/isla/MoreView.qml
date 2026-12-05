// «Más»: el resto de los paneles en una cuadrícula, para que las pestañas de arriba queden limpias.
import QtQuick

Item {
    id: root
    property bool tech: false                 // «Modo técnico»: esquinas rectas, bordes de 1 px y letra monoespaciada
    readonly property string fam: tech ? "JetBrainsMono Nerd Font" : ""
    function sq(r) { return tech ? 0 : r }
    property color fg: "#c2c7cf"
    property color accent: "#cbb693"
    signal pick(string key)

    readonly property var options: [
        { k: "projects", t: "Proyectos", n: "Empieza un chat en uno" },
        { k: "pomodoro", t: "Pomodoro", n: "La taza y tus tareas" }, { k: "usage", t: "Consumo", n: "Tu plan de Claude" },
        { k: "spotify", t: "Spotify", n: "Qué suena" }, { k: "containers", t: "Docker", n: "Lo que corre en DevHerd" },
        { k: "servers", t: "SSH", n: "Servidores de ~/.ssh/config" }, { k: "themes", t: "Temas", n: "Colores de la isla" }]

    Grid {
        width: parent.width; columns: 3; spacing: 6
        Repeater {
            model: root.options
            delegate: Rectangle {
                width: (root.width - 12) / 3; height: 38; radius: root.sq(10)
                border.width: root.tech ? 1 : 0; border.color: Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.22)
                color: hit.containsMouse ? Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.14) : Qt.rgba(root.fg.r, root.fg.g, root.fg.b, 0.07)
                Column {
                    anchors.verticalCenter: parent.verticalCenter; x: 10; width: parent.width - 20
                    Text { font.family: root.fam; text: modelData.t; color: root.fg; font.pixelSize: 13; font.bold: true; width: parent.width; elide: Text.ElideRight }
                    Text { font.family: root.fam; text: modelData.n; color: root.fg; opacity: 0.55; font.pixelSize: 10; width: parent.width; elide: Text.ElideRight }
                }
                MouseArea { id: hit; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: root.pick(modelData.k) }
            }
        }
    }
}
