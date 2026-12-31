module Decode exposing (liveState, snapshot)

import Json.Decode as D exposing (Decoder)
import Json.Decode.Pipeline exposing (optional, required)
import Types exposing (..)


snapshot : Decoder Snapshot
snapshot =
    D.succeed Snapshot
        |> required "system" systemInfo
        |> required "hardware" hardware
        |> required "asus" (D.nullable asusState)
        |> required "display" displayState
        |> required "appearance" appearanceState
        |> required "battery" (D.nullable batteryState)
        |> required "health" systemHealth
        |> required "resources" resourcesState
        |> required "capabilities" capabilities


liveState : Decoder LiveState
liveState =
    D.map5 LiveState
        (D.field "asus" (D.nullable asusState))
        (D.field "display" displayState)
        (D.field "battery" (D.nullable batteryState))
        (D.field "health" systemHealth)
        (D.field "resources" resourcesState)


systemHealth : Decoder SystemHealth
systemHealth =
    D.map4 SystemHealth
        (D.field "cpu_temp" (D.nullable D.float))
        (D.field "gpu_temp" (D.nullable D.float))
        (D.field "fan_rpm" (D.nullable D.int))
        (D.field "power_watts" (D.nullable D.float))


resourcesState : Decoder ResourcesState
resourcesState =
    D.map5 ResourcesState
        (D.field "memory" (D.nullable memoryState))
        (D.field "top_memory" (D.list memoryApp))
        (D.field "graphics_bytes" D.int)
        (D.field "other_bytes" D.int)
        (D.field "storage" (D.list storageVolume))


memoryApp : Decoder MemoryApp
memoryApp =
    D.map4 MemoryApp
        (D.field "name" D.string)
        (D.field "processes" D.int)
        (D.field "bytes" D.int)
        (D.field "compressed_bytes" D.int)


memoryState : Decoder MemoryState
memoryState =
    D.map5 MemoryState
        (D.field "total_bytes" D.int)
        (D.field "used_bytes" D.int)
        (D.field "available_bytes" D.int)
        (D.field "swap_total_bytes" D.int)
        (D.field "swap_used_bytes" D.int)


storageVolume : Decoder StorageVolume
storageVolume =
    D.map5 StorageVolume
        (D.field "name" D.string)
        (D.field "mount" D.string)
        (D.field "total_bytes" D.int)
        (D.field "used_bytes" D.int)
        (D.field "free_bytes" D.int)


systemInfo : Decoder SystemInfo
systemInfo =
    D.map6 SystemInfo
        (D.field "product" D.string)
        (D.field "vendor" D.string)
        (D.field "kernel" D.string)
        (D.field "os" D.string)
        (D.field "session_type" D.string)
        (D.field "desktop" D.string)


hardware : Decoder Hardware
hardware =
    D.succeed Hardware
        |> required "cpu" D.string
        |> required "cores" D.int
        |> required "threads" D.int
        |> required "max_mhz" (D.nullable D.int)
        |> required "gpus" (D.list D.string)
        |> required "disks" (D.list disk)
        |> required "network" (D.list D.string)
        |> required "bios" (D.nullable D.string)
        |> required "board" (D.nullable D.string)
        |> required "battery_model" (D.nullable D.string)
        |> required "battery_design_wh" (D.nullable D.float)


disk : Decoder Disk
disk =
    D.map2 Disk
        (D.field "model" D.string)
        (D.field "size_bytes" D.int)


asusState : Decoder AsusState
asusState =
    D.map6 AsusState
        (D.field "daemon_version" D.string)
        (D.field "profiles" profileState)
        (D.field "aura" (D.nullable auraState))
        (D.field "charge" (D.nullable armouryAttr))
        (D.field "charge_threshold" (D.nullable D.int))
        (D.field "dgpu" (D.nullable armouryAttr))


profileState : Decoder ProfileState
profileState =
    D.map7 ProfileState
        (D.field "current" D.int)
        (D.field "current_label" D.string)
        (D.field "choices" (D.list profileChoice))
        (D.field "on_ac" D.int)
        (D.field "on_ac_label" D.string)
        (D.field "on_battery" D.int)
        (D.field "on_battery_label" D.string)


profileChoice : Decoder ProfileChoice
profileChoice =
    D.map2 ProfileChoice
        (D.field "value" D.int)
        (D.field "label" D.string)


auraState : Decoder AuraState
auraState =
    D.map8 AuraState
        (D.field "mode" D.int)
        (D.field "mode_label" D.string)
        (D.field "colour1" (D.list D.int))
        (D.field "colour2" (D.list D.int))
        (D.field "speed" D.string)
        (D.field "direction" D.string)
        (D.field "brightness" D.int)
        (D.field "modes" (D.list auraMode))


auraMode : Decoder AuraMode
auraMode =
    D.map2 AuraMode
        (D.field "id" D.int)
        (D.field "label" D.string)


armouryAttr : Decoder ArmouryAttr
armouryAttr =
    D.map4 ArmouryAttr
        (D.field "name" D.string)
        (D.field "current" D.int)
        (D.field "current_label" D.string)
        (D.field "possible" (D.list armouryOption))


armouryOption : Decoder ArmouryOption
armouryOption =
    D.map2 ArmouryOption
        (D.field "value" D.int)
        (D.field "label" D.string)


displayState : Decoder DisplayState
displayState =
    D.map4 DisplayState
        (D.field "outputs" (D.list displayOutput))
        (D.field "brightness" (D.nullable D.int))
        (D.field "screen_off_when_idle" D.bool)
        (D.field "error" (D.nullable D.string))


displayOutput : Decoder DisplayOutput
displayOutput =
    D.map7 DisplayOutput
        (D.field "name" D.string)
        (D.field "enabled" D.bool)
        (D.field "connected" D.bool)
        (D.field "current_mode" D.string)
        (D.field "scale" D.float)
        (D.field "rotation" D.int)
        (D.field "modes" (D.list displayMode))


displayMode : Decoder DisplayMode
displayMode =
    D.map5 DisplayMode
        (D.field "id" D.string)
        (D.field "name" D.string)
        (D.field "width" D.int)
        (D.field "height" D.int)
        (D.field "refresh" D.float)


appearanceState : Decoder AppearanceState
appearanceState =
    D.succeed AppearanceState
        |> required "wallpapers" (D.list wallpaperItem)
        |> required "current_wallpaper" (D.nullable D.string)
        |> optional "current_wallpaper_url" (D.nullable D.string) Nothing
        |> required "lock_wallpaper" (D.nullable D.string)
        |> optional "lock_wallpaper_url" (D.nullable D.string) Nothing
        |> required "lookandfeel" (D.list namedId)
        |> required "current_lookandfeel" D.string
        |> required "color_schemes" (D.list D.string)
        |> required "current_color_scheme" D.string
        |> required "desktop_themes" (D.list D.string)
        |> required "current_desktop_theme" D.string
        |> required "icon_themes" (D.list D.string)
        |> required "current_icon_theme" D.string
        |> required "cursor_themes" (D.list namedId)
        |> required "current_cursor_theme" D.string
        |> required "night_light" nightLightState
        |> required "live_wallpapers" (D.list liveWallpaper)
        |> required "current_live_wallpaper" (D.nullable D.string)
        |> required "error" (D.nullable D.string)


liveWallpaper : Decoder LiveWallpaper
liveWallpaper =
    D.map6 LiveWallpaper
        (D.field "name" D.string)
        (D.field "path" D.string)
        (D.oneOf
            [ D.field "preview_url" (D.nullable D.string)
            , D.succeed Nothing
            ]
        )
        (D.field "width" D.int)
        (D.field "height" D.int)
        (D.field "seconds" D.float)


wallpaperItem : Decoder WallpaperItem
wallpaperItem =
    D.map3 WallpaperItem
        (D.field "name" D.string)
        (D.field "path" D.string)
        (D.oneOf
            [ D.field "preview_url" (D.nullable D.string)
            , D.succeed Nothing
            ]
        )


namedId : Decoder NamedId
namedId =
    D.map2 NamedId
        (D.field "id" D.string)
        (D.field "name" D.string)


nightLightState : Decoder NightLightState
nightLightState =
    D.map2 NightLightState
        (D.field "enabled" D.bool)
        (D.field "temperature" D.int)


batteryState : Decoder BatteryState
batteryState =
    D.map4 BatteryState
        (D.field "capacity" D.int)
        (D.field "status" D.string)
        (D.field "cycles" (D.nullable D.int))
        (D.field "health" (D.nullable D.float))


capabilities : Decoder Capabilities
capabilities =
    D.map5 Capabilities
        (D.field "asusd" D.bool)
        (D.field "aura" D.bool)
        (D.field "kscreen" D.bool)
        (D.field "power_profiles_daemon" D.bool)
        (D.field "warnings" (D.list D.string))
