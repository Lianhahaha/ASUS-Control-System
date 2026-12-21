port module Api exposing
    ( applyPreset
    , getLiveState
    , pickWallpaper
    , requestSnapshot
    , setAura
    , setAuraLive
    , setBrightness
    , setBrightnessLive
    , setChargeLimit
    , setChargeLimitLive
    , setColorScheme
    , setCursorTheme
    , setDesktopTheme
    , setDisplayMode
    , setDisplayScale
    , setIconTheme
    , setLiveWallpaper
    , setLockWallpaper
    , startAsusd
    , stopLiveWallpaper
    , pickLiveWallpaper
    , setLookandfeel
    , setLook
    , setNightLight
    , setScreenOffWhenIdle
    , setNightLightLive
    , setProfile
    , setProfileLive
    , setProfileOnAc
    , setProfileOnBattery
    , setWallpaper
    , toElm
    )

import Json.Decode as Decode
import Json.Encode as Encode
import Theme exposing (Look)
import Types exposing (AuraRequest, WallpaperTarget(..))


port fromElm : Encode.Value -> Cmd msg


port toElm : (Decode.Value -> msg) -> Sub msg


requestSnapshot : Cmd msg
requestSnapshot =
    fromElm (Encode.object [ ( "kind", Encode.string "getSnapshot" ) ])


getLiveState : Cmd msg
getLiveState =
    fromElm (Encode.object [ ( "kind", Encode.string "getLiveState" ) ])


applyPreset : String -> Cmd msg
applyPreset name =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "applyPreset" )
            , ( "name", Encode.string name )
            ]
        )


setProfileOnAc : Int -> Cmd msg
setProfileOnAc profile =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setProfileOnAc" )
            , ( "profile", Encode.int profile )
            ]
        )


setProfileOnBattery : Int -> Cmd msg
setProfileOnBattery profile =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setProfileOnBattery" )
            , ( "profile", Encode.int profile )
            ]
        )


setAura : AuraRequest -> Cmd msg
setAura request =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setAura" )
            , ( "data", auraValue request )
            ]
        )


setAuraLive : AuraRequest -> Cmd msg
setAuraLive request =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setAuraLive" )
            , ( "data", auraValue request )
            ]
        )


auraValue : AuraRequest -> Encode.Value
auraValue request =
    Encode.object
        [ ( "mode", Encode.int request.mode )
        , ( "colour1", Encode.list Encode.int request.colour1 )
        , ( "colour2", Encode.list Encode.int request.colour2 )
        , ( "speed", Encode.string request.speed )
        , ( "direction", Encode.string request.direction )
        , ( "brightness", Encode.int request.brightness )
        ]


setProfile : Int -> Cmd msg
setProfile profile =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setProfile" )
            , ( "profile", Encode.int profile )
            ]
        )


setChargeLimit : Int -> Cmd msg
setChargeLimit percent =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setChargeLimit" )
            , ( "percent", Encode.int percent )
            ]
        )


setChargeLimitLive : Int -> Cmd msg
setChargeLimitLive percent =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setChargeLimitLive" )
            , ( "percent", Encode.int percent )
            ]
        )


setProfileLive : Int -> Cmd msg
setProfileLive profile =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setProfileLive" )
            , ( "profile", Encode.int profile )
            ]
        )


setWallpaper : String -> Cmd msg
setWallpaper path =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setWallpaper" )
            , ( "path", Encode.string path )
            ]
        )


setLiveWallpaper : String -> Cmd msg
setLiveWallpaper path =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setLiveWallpaper" )
            , ( "path", Encode.string path )
            ]
        )


startAsusd : Cmd msg
startAsusd =
    fromElm (Encode.object [ ( "kind", Encode.string "startAsusd" ) ])


stopLiveWallpaper : Cmd msg
stopLiveWallpaper =
    fromElm (Encode.object [ ( "kind", Encode.string "stopLiveWallpaper" ) ])


pickLiveWallpaper : Cmd msg
pickLiveWallpaper =
    fromElm (Encode.object [ ( "kind", Encode.string "pickLiveWallpaper" ) ])


setLockWallpaper : String -> Cmd msg
setLockWallpaper path =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setLockWallpaper" )
            , ( "path", Encode.string path )
            ]
        )


pickWallpaper : WallpaperTarget -> Cmd msg
pickWallpaper target =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "pickWallpaper" )
            , ( "target"
              , Encode.string
                    (case target of
                        DesktopWallpaper ->
                            "desktop"

                        LockWallpaper ->
                            "lock"
                    )
              )
            ]
        )


setLookandfeel : String -> Cmd msg
setLookandfeel id =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setLookandfeel" )
            , ( "id", Encode.string id )
            ]
        )


setColorScheme : String -> Cmd msg
setColorScheme name =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setColorScheme" )
            , ( "name", Encode.string name )
            ]
        )


setDesktopTheme : String -> Cmd msg
setDesktopTheme name =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setDesktopTheme" )
            , ( "name", Encode.string name )
            ]
        )


setIconTheme : String -> Cmd msg
setIconTheme name =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setIconTheme" )
            , ( "name", Encode.string name )
            ]
        )


setCursorTheme : String -> Cmd msg
setCursorTheme name =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setCursorTheme" )
            , ( "name", Encode.string name )
            ]
        )


setLook : Look -> Cmd msg
setLook look =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setLook" )
            , ( "look"
              , Encode.object
                    [ ( "colours", Encode.string look.colours )
                    , ( "accent", Encode.string look.accent )
                    ]
              )
            ]
        )


setNightLight : Bool -> Int -> Cmd msg
setNightLight enabled temperature =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setNightLight" )
            , ( "enabled", Encode.bool enabled )
            , ( "temperature", Encode.int temperature )
            ]
        )


setScreenOffWhenIdle : Bool -> Cmd msg
setScreenOffWhenIdle enabled =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setScreenOffWhenIdle" )
            , ( "enabled", Encode.bool enabled )
            ]
        )


setDisplayMode : String -> String -> Cmd msg
setDisplayMode output modeId =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setDisplayMode" )
            , ( "output", Encode.string output )
            , ( "modeId", Encode.string modeId )
            ]
        )


setDisplayScale : String -> Float -> Cmd msg
setDisplayScale output scale =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setDisplayScale" )
            , ( "output", Encode.string output )
            , ( "scale", Encode.float scale )
            ]
        )


setBrightness : Int -> Cmd msg
setBrightness percent =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setBrightness" )
            , ( "percent", Encode.int percent )
            ]
        )


setBrightnessLive : Int -> Cmd msg
setBrightnessLive percent =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setBrightnessLive" )
            , ( "percent", Encode.int percent )
            ]
        )


setNightLightLive : Bool -> Int -> Cmd msg
setNightLightLive enabled temperature =
    fromElm
        (Encode.object
            [ ( "kind", Encode.string "setNightLightLive" )
            , ( "enabled", Encode.bool enabled )
            , ( "temperature", Encode.int temperature )
            ]
        )
