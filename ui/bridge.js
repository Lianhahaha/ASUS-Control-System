(function () {
  "use strict";

  // The app's own colours, kept between launches. See css/themes.css.
  const LOOK = "look";

  function savedLook() {
    try {
      return JSON.parse(localStorage.getItem(LOOK));
    } catch (error) {
      return null;
    }
  }

  function showLook(look) {
    Object.assign(document.documentElement.dataset, look);
  }

  const look = savedLook();
  showLook(look);
  const app = Elm.Main.init({ node: document.getElementById("app"), flags: look });
  const tauri = window.__TAURI__;

  // The keyboard preview animates forever; stop repainting it when nobody is
  // looking at this window.
  function trackFocus() {
    document.documentElement.classList.toggle("window-idle", !document.hasFocus());
  }
  window.addEventListener("focus", trackFocus);
  window.addEventListener("blur", trackFocus);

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

  function assetUrl(path) {
    if (!path) return null;
    try {
      return tauri.core.convertFileSrc(path);
    } catch (error) {
      return null;
    }
  }

  let lastMutationAt = 0;

  function decorate(data) {
    if (!data || !data.appearance) return data;
    const appearance = data.appearance;
    appearance.wallpapers = (appearance.wallpapers || []).map(function (wallpaper) {
      return Object.assign({}, wallpaper, {
        preview_url: assetUrl(wallpaper.preview_path || wallpaper.path)
      });
    });
    appearance.live_wallpapers = (appearance.live_wallpapers || []).map(function (video) {
      return Object.assign({}, video, { preview_url: assetUrl(video.preview_path) });
    });
    appearance.current_wallpaper_url = assetUrl(appearance.current_wallpaper);
    appearance.lock_wallpaper_url = assetUrl(appearance.lock_wallpaper);
    return data;
  }

  async function snapshot(command, args) {
    const data = await tauri.core.invoke(command, args);
    send("snapshot", { data: decorate(data) });
  }

  app.ports.fromElm.subscribe(async function (message) {
    try {
      if (!message || !message.kind) return;

      if (message.kind === "setLook") {
        showLook(message.look);
        localStorage.setItem(LOOK, JSON.stringify(message.look));
        return;
      }

      if (message.kind !== "getSnapshot" && message.kind !== "getLiveState") {
        // Keep the 3s poll from overwriting an optimistic update or an
        // in-progress slider drag with a slightly older daemon snapshot.
        lastMutationAt = Date.now();
      }

      switch (message.kind) {
        case "getSnapshot":
          await snapshot("get_snapshot");
          break;

        case "getLiveState":
          await tauri.core.invoke("get_live_state").then(function (data) {
            send("liveState", { data: data });
          });
          break;

        case "applyPreset":
          await snapshot("apply_preset", { name: message.name });
          break;

        case "setProfileOnAc":
          await tauri.core.invoke("set_profile_on_ac", {
            profile: message.profile
          });
          break;

        case "setProfileOnBattery":
          await tauri.core.invoke("set_profile_on_battery", {
            profile: message.profile
          });
          break;

        case "setAura":
          await snapshot("set_aura", { request: message.data });
          break;

        case "setAuraLive":
          await tauri.core.invoke("set_aura_live", { request: message.data });
          break;

        case "setBrightnessLive":
          await tauri.core.invoke("set_brightness_live", {
            percent: message.percent
          });
          break;

        case "setNightLightLive":
          await tauri.core.invoke("set_night_light_live", {
            request: {
              enabled: message.enabled,
              temperature: message.temperature
            }
          });
          break;

        case "setProfile":
          await snapshot("set_profile", { profile: message.profile });
          break;

        case "setProfileLive":
          await tauri.core.invoke("set_profile_live", {
            profile: message.profile
          });
          break;

        case "setChargeLimit":
          await snapshot("set_charge_limit", { percent: message.percent });
          break;

        case "setChargeLimitLive":
          await tauri.core.invoke("set_charge_limit_live", {
            percent: message.percent
          });
          break;

        case "setWallpaper":
          await snapshot("set_wallpaper", { path: message.path });
          break;

        case "setLiveWallpaper":
          await snapshot("set_live_wallpaper", { path: message.path });
          break;

        case "startAsusd":
          await snapshot("start_asusd");
          break;
        case "stopLiveWallpaper":
          await snapshot("stop_live_wallpaper");
          break;

        case "pickLiveWallpaper": {
          const path = await tauri.core.invoke("pick_live_wallpaper");
          if (path) {
            await snapshot("set_live_wallpaper", { path: path });
          } else {
            send("idle");
          }
          break;
        }

        case "setLockWallpaper":
          await snapshot("set_lock_wallpaper", { path: message.path });
          break;

        case "pickWallpaper": {
          const path = await tauri.core.invoke("pick_wallpaper");
          if (path) {
            const command =
              message.target === "lock" ? "set_lock_wallpaper" : "set_wallpaper";
            await snapshot(command, { path: path });
          } else {
            send("idle");
          }
          break;
        }

        case "setLookandfeel":
          await snapshot("set_lookandfeel", { id: message.id });
          break;

        case "setColorScheme":
          await snapshot("set_color_scheme", { name: message.name });
          break;

        case "setDesktopTheme":
          await snapshot("set_desktop_theme", { name: message.name });
          break;

        case "setIconTheme":
          await snapshot("set_icon_theme", { name: message.name });
          break;

        case "setCursorTheme":
          await snapshot("set_cursor_theme", { name: message.name });
          break;

        case "setScreenOffWhenIdle":
          await snapshot("set_screen_off_when_idle", {
            enabled: message.enabled
          });
          break;

        case "setNightLight":
          await snapshot("set_night_light", {
            request: {
              enabled: message.enabled,
              temperature: message.temperature
            }
          });
          break;

        case "setDisplayMode":
          await snapshot("set_display_mode", {
            request: { output: message.output, mode_id: message.modeId }
          });
          break;

        case "setDisplayScale":
          await snapshot("set_display_scale", {
            request: { output: message.output, scale: message.scale }
          });
          break;

        case "setBrightness":
          await snapshot("set_brightness", { percent: message.percent });
          break;

        default:
          break;
      }
    } catch (error) {
      const message = String(error);
      send("error", { message: message });
      try {
        await Promise.race([
          snapshot("get_snapshot"),
          new Promise(function (_resolve, reject) {
            setTimeout(function () {
              reject(new Error("snapshot refresh timed out"));
            }, 2000);
          })
        ]);
      } catch (refreshError) {
        // The refresh is best-effort; never hide the original error.
      }
      send("error", { message: message });
    }
  });

  let livePollBusy = false;
  async function pollLiveState() {
    if (livePollBusy) return;
    if (document.visibilityState === "hidden") return;
    if (Date.now() - lastMutationAt < 2000) return;
    livePollBusy = true;
    try {
      const data = await tauri.core.invoke("get_live_state");
      send("liveState", { data: data });
    } catch (error) {
      // Polling is best-effort; the explicit Refresh still reports errors.
    }
    livePollBusy = false;
  }

  document.addEventListener("visibilitychange", function () {
    if (document.visibilityState === "visible") pollLiveState();
  });
  setInterval(pollLiveState, 3000);
  pollLiveState();
})();
