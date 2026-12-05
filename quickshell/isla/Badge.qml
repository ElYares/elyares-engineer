// La insignia de un agente: un círculo del color del personaje con sus dos letras. Sin imágenes ni animación:
// se lee a 18 px y no cuesta CPU. El aro dice el gesto (verde trabajando, ámbar si pide algo, rojo si falló).
import QtQuick

Item {
    id: root
    property string role: "engineer"
    property color tone: "#cbb693"         // el color del personaje (nunca verde, ámbar ni rojo: esos son de los avisos)
    property color ring: "transparent"     // el aro del gesto; transparente = sin aro
    property int size: 26
    readonly property var letters: ({ engineer: "En", architect: "Ar", auditor: "Au", reviewer: "Re", designer: "De", mobile: "Mo",
                                      devops: "Dv", researcher: "Rs", coach: "Co", analyst: "An", tester: "Te" })
    implicitWidth: size; implicitHeight: size

    Rectangle {
        anchors.fill: parent; radius: width / 2
        color: root.tone
        border.width: root.ring.a > 0 ? Math.max(2, root.size / 11) : 0
        border.color: root.ring
    }
    Text {
        anchors.centerIn: parent
        text: root.letters[root.role] || root.role.slice(0, 2)
        font.pixelSize: Math.round(root.size * 0.42); font.bold: true
        color: root.tone.hslLightness > 0.6 ? "#101318" : "#ffffff"
    }
}
