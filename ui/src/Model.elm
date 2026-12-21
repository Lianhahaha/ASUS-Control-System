module Model exposing (..)

{-| Application state, messages, and the pure functions that change state.

Live controls update the model optimistically, then the bridge writes to the
hardware. The 3 s poll reconciles anything that changed outside the app.

-}

import Json.Decode as Json
import Theme exposing (Look)
import Types exposing (..)


type alias Model =
    { state : LoadState
    , busy : Bool
    , error : Maybe String
    , colourTarget : ColourTarget
    , page : Page
    , healthHistory : List HealthSample
    , hoveredSample : Maybe Int
    , wallpaperTarget : WallpaperTarget
    , memoryAppsOpen : Bool
    , look : Look
    }


type alias HealthSample =
    { cpuTemp : Maybe Float
    , gpuTemp : Maybe Float
    }


type ColourTarget
    = Primary
    | Secondary


type Page
    = Overview
    | Performance
    | Keyboard
    | Display
    | Appearance
    | Themes
    | Battery
    | System


type LoadState
    = Loading
    | Ready Snapshot
    | Failed String


type Msg
    = GotMessage Json.Value
    | Reload
    | SetAura AuraRequest
    | ChooseColourTarget ColourTarget
    | PresetColour ColourTarget ( Int, Int, Int )
    | SetWallpaper String
    | SetLockWallpaper String
    | SetLiveWallpaper String
    | StopLiveWallpaper
    | StartAsusd
    | PickLiveWallpaper
    | PickWallpaper WallpaperTarget
    | SetLookandfeel String
    | SetColorScheme String
    | SetDesktopTheme String
    | SetIconTheme String
    | SetCursorTheme String
    | SetLook Look
    | SetNightLight Bool Int
    | SetScreenOffWhenIdle Bool
    | ToggleMemoryApps
    | SetDisplayMode String String
    | SetDisplayScale String Float
    | SetProfile Int
    | SetChargeLimit Int
    | SetProfileOnAc Int
    | SetProfileOnBattery Int
    | ApplyPreset String
    | GoToPage Page
    | LiveColour ColourTarget Int String
    | LiveBrightness Int
    | LiveNightLight Bool String
    | HoverSample (Maybe Int)
    | ChooseWallpaperTarget WallpaperTarget
    | DragNightLight String
    | DismissError
    | NoOp


channel : Int -> List Int -> Int
channel index rgb =
    Maybe.withDefault 0 (List.head (List.drop index rgb))


auraRequest : AuraState -> AuraRequest
auraRequest aura =
    { mode = aura.mode
    , colour1 = aura.colour1
    , colour2 = aura.colour2
    , speed = aura.speed
    , direction = aura.direction
    , brightness = aura.brightness
    }


currentAura : Model -> Maybe AuraState
currentAura model =
    case model.state of
        Ready snapshot ->
            Maybe.andThen .aura snapshot.asus

        _ ->
            Nothing


currentColour : ColourTarget -> Model -> ( Int, Int, Int )
currentColour target model =
    case currentAura model of
        Just aura ->
            tupleFromList
                (case target of
                    Primary ->
                        aura.colour1

                    Secondary ->
                        aura.colour2
                )

        Nothing ->
            ( 255, 255, 255 )


pushHealth : SystemHealth -> List HealthSample -> List HealthSample
pushHealth health history =
    List.take 40
        ({ cpuTemp = health.cpuTemp
         , gpuTemp = health.gpuTemp
         }
            :: history
        )


mergeLiveState : LiveState -> Model -> Model
mergeLiveState live model =
    case model.state of
        Ready snapshot ->
            let
                hasAsus =
                    live.asus /= Nothing

                hasAura =
                    Maybe.map (\asus -> asus.aura /= Nothing) live.asus
                        |> Maybe.withDefault False

                hasKscreen =
                    live.display.error == Nothing

                baseCapabilities =
                    snapshot.capabilities

                capabilities =
                    { baseCapabilities
                        | asusd = hasAsus
                        , aura = hasAura
                        , kscreen = hasKscreen
                    }
            in
            { model
                | state =
                    Ready
                        { snapshot
                            | asus = live.asus
                            , display = live.display
                            , battery = live.battery
                            , health = live.health
                            , resources = live.resources
                            , capabilities = capabilities
                        }
            }

        _ ->
            model


updateProfile : Int -> Model -> Model
updateProfile value model =
    case model.state of
        Ready snapshot ->
            case snapshot.asus of
                Just asus ->
                    let
                        baseProfiles =
                            asus.profiles

                        label =
                            baseProfiles.choices
                                |> List.filter (\choice -> choice.value == value)
                                |> List.head
                                |> Maybe.map .label
                                |> Maybe.withDefault baseProfiles.currentLabel

                        profiles =
                            { baseProfiles
                                | current = value
                                , currentLabel = label
                            }
                    in
                    { model
                        | state =
                            Ready
                                { snapshot
                                    | asus = Just { asus | profiles = profiles }
                                }
                    }

                Nothing ->
                    model

        _ ->
            model


updateProfileOnAc : Int -> Model -> Model
updateProfileOnAc value model =
    updateProfilePreference True value model


updateProfileOnBattery : Int -> Model -> Model
updateProfileOnBattery value model =
    updateProfilePreference False value model


updateProfilePreference : Bool -> Int -> Model -> Model
updateProfilePreference onAc value model =
    case model.state of
        Ready snapshot ->
            case snapshot.asus of
                Just asus ->
                    let
                        baseProfiles =
                            asus.profiles

                        label =
                            baseProfiles.choices
                                |> List.filter (\choice -> choice.value == value)
                                |> List.head
                                |> Maybe.map .label
                                |> Maybe.withDefault
                                    (if onAc then
                                        baseProfiles.onAcLabel

                                     else
                                        baseProfiles.onBatteryLabel
                                    )

                        profiles =
                            if onAc then
                                { baseProfiles | onAc = value, onAcLabel = label }

                            else
                                { baseProfiles | onBattery = value, onBatteryLabel = label }
                    in
                    { model
                        | state =
                            Ready
                                { snapshot
                                    | asus = Just { asus | profiles = profiles }
                                }
                    }

                Nothing ->
                    model

        _ ->
            model


updateChargeLimit : Int -> Model -> Model
updateChargeLimit value model =
    case model.state of
        Ready snapshot ->
            case snapshot.asus of
                Just asus ->
                    { model
                        | state =
                            Ready
                                { snapshot
                                    | asus = Just { asus | chargeThreshold = Just value }
                                }
                    }

                Nothing ->
                    model

        _ ->
            model


updateAura : AuraRequest -> Model -> Model
updateAura request model =
    case model.state of
        Ready snapshot ->
            case snapshot.asus of
                Just asus ->
                    case asus.aura of
                        Just aura ->
                            let
                                modeLabel =
                                    aura.modes
                                        |> List.filter (\mode -> mode.id == request.mode)
                                        |> List.head
                                        |> Maybe.map .label
                                        |> Maybe.withDefault aura.modeLabel

                                nextAura =
                                    { aura
                                        | mode = request.mode
                                        , modeLabel = modeLabel
                                        , colour1 = request.colour1
                                        , colour2 = request.colour2
                                        , speed = request.speed
                                        , direction = request.direction
                                        , brightness = request.brightness
                                    }
                            in
                            { model
                                | state =
                                    Ready
                                        { snapshot
                                            | asus = Just { asus | aura = Just nextAura }
                                        }
                            }

                        Nothing ->
                            model

                Nothing ->
                    model

        _ ->
            model


updateAuraColour : ColourTarget -> ( Int, Int, Int ) -> Model -> Model
updateAuraColour target ( red, green, blue ) model =
    case model.state of
        Ready snapshot ->
            case snapshot.asus of
                Just asus ->
                    case asus.aura of
                        Just aura ->
                            let
                                nextAura =
                                    case target of
                                        Primary ->
                                            { aura | colour1 = [ red, green, blue ] }

                                        Secondary ->
                                            { aura | colour2 = [ red, green, blue ] }
                            in
                            { model
                                | state =
                                    Ready
                                        { snapshot
                                            | asus = Just { asus | aura = Just nextAura }
                                        }
                            }

                        Nothing ->
                            model

                Nothing ->
                    model

        _ ->
            model


updateBrightness : Int -> Model -> Model
updateBrightness value model =
    case model.state of
        Ready snapshot ->
            let
                display =
                    snapshot.display
            in
            { model
                | state =
                    Ready
                        { snapshot
                            | display = { display | brightness = Just value }
                        }
            }

        _ ->
            model


updateNightLight : Bool -> Int -> Model -> Model
updateNightLight enabled temperature model =
    case model.state of
        Ready snapshot ->
            let
                appearance =
                    snapshot.appearance
            in
            { model
                | state =
                    Ready
                        { snapshot
                            | appearance =
                                { appearance
                                    | nightLight =
                                        { enabled = enabled, temperature = temperature }
                                }
                        }
            }

        _ ->
            model


setChannel : Int -> Int -> ( Int, Int, Int ) -> ( Int, Int, Int )
setChannel channelIndex value ( red, green, blue ) =
    case channelIndex of
        0 ->
            ( value, green, blue )

        1 ->
            ( red, value, blue )

        _ ->
            ( red, green, value )


tupleFromList : List Int -> ( Int, Int, Int )
tupleFromList rgb =
    ( channel 0 rgb, channel 1 rgb, channel 2 rgb )
