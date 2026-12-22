"use strict";
const element = id => document.getElementById(id);
const german = navigator.language.startsWith("de");
const message = (en, de) => german ? de : en;
if (german) {
    document.documentElement.lang = "de";
    document.querySelector("h1").textContent = "Raumeinladung";
    document.title = "SquadSpeak · Raumeinladung";
    element("open").textContent = "SquadSpeak öffnen";
    const compatibility = element("compatibility");
    compatibility.textContent = compatibility.dataset.de;
    compatibility.lang = "de";
    element("install").textContent = "SquadSpeak herunterladen";
    element("manual").firstChild.textContent = "Einladung";
}

// The native client validates the checksum and verifies the device over TLS.
// A preview or a crawler never connects to the host.
function showInvitation() {
    const code = location.hash.slice(1);
    const valid = /^sq:[A-Za-z0-9_-]{27,470}(?:\.[0-9a-f]{64})?$/.test(code);
    element("manual").hidden = true;
    element("manual").querySelector("input").value = "";
    element("open").hidden = element("copy").hidden = !valid;
    element("open").removeAttribute("href");
    element("copy").textContent = message("Copy invitation", "Einladung kopieren");
    element("description").textContent = !code
        ? message("Open the full link you received from the host.",
                  "Öffne den vollständigen Link, den du vom Host erhalten hast.")
        : valid
        ? message("New guests need approval. You can also paste the link into Add a room.",
                  "Neue Gäste brauchen eine Freigabe. Du kannst den Link auch unter „Raum hinzufügen“ einfügen.")
        : message("This invitation is incomplete. Ask the host for a new link.",
                  "Die Einladung ist unvollständig. Bitte den Host um einen neuen Link.");
    if (valid) element("open").href = "squadspeak://join/#" + code;
}
element("copy").addEventListener("click", async () => {
    const url = location.origin + location.pathname + location.hash;
    try {
        await navigator.clipboard.writeText(url);
        element("copy").textContent = message("Copied", "Kopiert");
    } catch {
        const input = element("manual").querySelector("input");
        element("manual").hidden = false;
        input.value = url;
        input.select();
    }
});
window.addEventListener("hashchange", showInvitation);
showInvitation();
