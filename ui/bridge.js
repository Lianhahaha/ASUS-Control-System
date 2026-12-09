(function () {
  "use strict";

  const app = Elm.Main.init({ node: document.getElementById("app") });
  const tauri = window.__TAURI__;

  function send(kind, payload) {
    app.ports.toElm.send(Object.assign({ kind: kind }, payload));
  }

  if (!tauri || !tauri.core) {
    send("error", {
      message:
        "Tauri bridge is unavailable. Start the app with `cargo tauri dev`."
    });
    return;
  }

  app.ports.fromElm.subscribe(async function (message) {
    try {
      if (message && message.kind === "getSnapshot") {
        const data = await tauri.core.invoke("get_snapshot");
        send("snapshot", { data: data });
      } else if (message && message.kind === "setAura") {
        const data = await tauri.core.invoke("set_aura", {
          request: message.data
        });
        send("snapshot", { data: data });
      }
    } catch (error) {
      send("error", { message: String(error) });
    }
  });

  if (tauri.event && tauri.event.listen) {
    tauri.event.listen("state-changed", function (event) {
      send("snapshot", { data: event.payload });
    });
  }
})();
