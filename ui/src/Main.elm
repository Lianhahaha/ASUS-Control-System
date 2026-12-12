module Main exposing (main)

import Api
import Browser
import Browser.Dom
import Browser.Events
import Decode
import Html exposing (..)
import Html.Attributes exposing (alt, attribute, class, disabled, id, selected, src, style, type_, value)
import Html.Events exposing (on, onClick, onInput, targetValue)
import Html.Lazy
import Json.Decode as Json
import Process
import Svg
import Svg.Attributes as SvgAttr
import Task
import Types exposing (..)


type alias Model =
    { state : LoadState
    , busy : Bool
    , error : Maybe String
    , colourTarget : ColourTarget
    , page : Page
    , swipeStart : Maybe Float
    , healthHistory : List HealthSample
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
    | Appearance
    | Presets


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
    | PickWallpaper WallpaperTarget
    | SetLookandfeel String
    | SetColorScheme String
    | SetDesktopTheme String
    | SetIconTheme String
    | SetCursorTheme String
    | SetNightLight Bool Int
    | SetDisplayMode String String
    | SetDisplayScale String Float
    | SetBrightness Int
    | SetProfile Int
    | SetChargeLimit Int
    | SetProfileOnAc Int
    | SetProfileOnBattery Int
    | ApplyPreset String
    | GoToPage Page
    | GoToSection Page String
    | LiveColour ColourTarget Int String
    | LiveBrightness Int
    | LiveNightLight Bool String
    | SwipeStart Float
    | SwipeEnd Float
    | SwipeCancel
    | CycleEffect Int
    | NoOp


init : () -> ( Model, Cmd Msg )
init _ =
    ( { state = Loading
      , busy = True
      , error = Nothing
      , colourTarget = Primary
      , page = Overview
      , swipeStart = Nothing
      , healthHistory = []
      }
    , Api.requestSnapshot
    )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotMessage value ->
            case Json.decodeValue (Json.field "kind" Json.string) value of
                Ok "snapshot" ->
                    case Json.decodeValue (Json.field "data" Decode.snapshot) value of
                        Ok snapshot ->
                            ( { model
                                | state = Ready snapshot
                                , busy = False
                                , error = Nothing
                                , healthHistory =
                                    pushHealth snapshot.health model.healthHistory
                              }
                            , Cmd.none
                            )

                        Err error ->
                            ( { model
                                | state =
                                    Failed
                                        ("Could not read the system snapshot: "
                                            ++ Json.errorToString error
                                        )
                                , busy = False
                              }
                            , Cmd.none
                            )

                Ok "liveState" ->
                    case Json.decodeValue (Json.field "data" Decode.liveState) value of
                        Ok live ->
                            let
                                merged =
                                    mergeLiveState live model
                            in
                            ( { merged
                                | healthHistory =
                                    pushHealth live.health model.healthHistory
                              }
                            , Cmd.none
                            )

                        Err error ->
                            ( { model
                                | error =
                                    Just ("Could not read live state: " ++ Json.errorToString error)
                              }
                            , Cmd.none
                            )

                Ok "error" ->
                    case Json.decodeValue (Json.field "message" Json.string) value of
                        Ok message ->
                            let
                                nextState =
                                    case model.state of
                                        Ready _ ->
                                            model.state

                                        _ ->
                                            Failed message
                            in
                            ( { model | state = nextState, busy = False, error = Just message }
                            , Cmd.none
                            )

                        Err error ->
                            ( { model | state = Failed (Json.errorToString error), busy = False }
                            , Cmd.none
                            )

                Ok "idle" ->
                    ( { model | busy = False }, Cmd.none )

                _ ->
                    ( { model
                        | state = Failed "Unknown message from the Tauri bridge"
                        , busy = False
                      }
                    , Cmd.none
                    )

        Reload ->
            ( { model | state = Loading, busy = True, error = Nothing }, Api.requestSnapshot )

        SetWallpaper path ->
            ( { model | busy = True, error = Nothing }, Api.setWallpaper path )

        SetLockWallpaper path ->
            ( { model | busy = True, error = Nothing }, Api.setLockWallpaper path )

        PickWallpaper target ->
            ( { model | busy = True, error = Nothing }, Api.pickWallpaper target )

        SetLookandfeel id ->
            ( { model | busy = True, error = Nothing }, Api.setLookandfeel id )

        SetColorScheme name ->
            ( { model | busy = True, error = Nothing }, Api.setColorScheme name )

        SetDesktopTheme name ->
            ( { model | busy = True, error = Nothing }, Api.setDesktopTheme name )

        SetIconTheme name ->
            ( { model | busy = True, error = Nothing }, Api.setIconTheme name )

        SetCursorTheme name ->
            ( { model | busy = True, error = Nothing }, Api.setCursorTheme name )

        SetNightLight enabled temperature ->
            let
                updated =
                    updateNightLight enabled temperature model
            in
            ( { updated | error = Nothing }, Api.setNightLightLive enabled temperature )

        SetDisplayMode output modeId ->
            ( { model | busy = True, error = Nothing }, Api.setDisplayMode output modeId )

        SetDisplayScale output scale ->
            ( { model | busy = True, error = Nothing }, Api.setDisplayScale output scale )

        SetBrightness percent ->
            ( { model | busy = True, error = Nothing }, Api.setBrightness percent )

        SetProfile profile ->
            let
                updated =
                    updateProfile profile model
            in
            ( { updated | error = Nothing }, Api.setProfileLive profile )

        SetChargeLimit percent ->
            let
                updated =
                    updateChargeLimit percent model
            in
            ( { updated | error = Nothing }, Api.setChargeLimitLive percent )

        SetProfileOnAc profile ->
            let
                updated =
                    updateProfileOnAc profile model
            in
            ( { updated | error = Nothing }, Api.setProfileOnAc profile )

        SetProfileOnBattery profile ->
            let
                updated =
                    updateProfileOnBattery profile model
            in
            ( { updated | error = Nothing }, Api.setProfileOnBattery profile )

        ApplyPreset name ->
            ( { model | busy = True, error = Nothing }, Api.applyPreset name )

        GoToPage page ->
            ( { model | page = page }
            , Task.attempt (\_ -> NoOp) (Browser.Dom.setViewport 0 0)
            )

        GoToSection page sectionId ->
            ( { model | page = page }, scrollToSection sectionId )

        LiveColour target channelIndex valueString ->
            case currentAura model of
                Just aura ->
                    let
                        ( currentRed, currentGreen, currentBlue ) =
                            currentColour target model

                        currentValue =
                            case channelIndex of
                                0 ->
                                    currentRed

                                1 ->
                                    currentGreen

                                _ ->
                                    currentBlue

                        value =
                            clamp 0 255
                                (Maybe.withDefault currentValue
                                    (String.toInt valueString)
                                )

                        ( red, green, blue ) =
                            setChannel channelIndex value
                                ( currentRed, currentGreen, currentBlue )

                        base =
                            auraRequest aura

                        request =
                            case target of
                                Primary ->
                                    { base | colour1 = [ red, green, blue ] }

                                Secondary ->
                                    { base | colour2 = [ red, green, blue ] }
                    in
                    ( updateAuraColour target ( red, green, blue ) model
                    , Api.setAuraLive request
                    )

                Nothing ->
                    ( model, Cmd.none )

        LiveBrightness percent ->
            let
                value =
                    clamp 1 100 percent
            in
            ( updateBrightness value model, Api.setBrightnessLive value )

        LiveNightLight enabled raw ->
            let
                temperature =
                    clamp 2500 6500 (Maybe.withDefault 4500 (String.toInt raw))
            in
            ( updateNightLight enabled temperature model
            , Api.setNightLightLive enabled temperature
            )

        SwipeStart x ->
            ( { model | swipeStart = Just x }, Cmd.none )

        SwipeEnd x ->
            case model.swipeStart of
                Just start ->
                    let
                        delta =
                            x - start

                        direction =
                            if delta < -40 then
                                1

                            else if delta > 40 then
                                -1

                            else
                                0
                    in
                    if direction == 0 then
                        ( { model | swipeStart = Nothing }, Cmd.none )

                    else
                        let
                            ( updated, command ) =
                                cycleEffect direction model
                        in
                        ( { updated | swipeStart = Nothing }, command )

                Nothing ->
                    ( model, Cmd.none )

        SwipeCancel ->
            ( { model | swipeStart = Nothing }, Cmd.none )

        CycleEffect direction ->
            cycleEffect direction model

        NoOp ->
            ( model, Cmd.none )

        SetAura request ->
            let
                updated =
                    updateAura request model
            in
            ( { updated | error = Nothing }, Api.setAuraLive request )

        ChooseColourTarget target ->
            ( { model | colourTarget = target }, Cmd.none )

        PresetColour target ( red, green, blue ) ->
            case currentAura model of
                Just aura ->
                    commitColour model aura target ( red, green, blue )

                Nothing ->
                    ( model, Cmd.none )


scrollToSection : String -> Cmd Msg
scrollToSection sectionId =
    Process.sleep 80
        |> Task.andThen (\_ -> Browser.Dom.getElement sectionId)
        |> Task.andThen
            (\element ->
                Browser.Dom.setViewport 0 (max 0 (element.element.y - 28))
            )
        |> Task.attempt (\_ -> NoOp)


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.batch
        [ Api.toElm GotMessage
        , Browser.Events.onKeyDown keyDecoder
        ]


keyDecoder : Json.Decoder Msg
keyDecoder =
    Json.map2 Tuple.pair
        (Json.field "key" Json.string)
        (Json.field "ctrlKey" Json.bool)
        |> Json.map
            (\( key, ctrl ) ->
                if not ctrl then
                    NoOp

                else
                    case key of
                        "d" ->
                            GoToPage Appearance

                        "o" ->
                            GoToPage Overview

                        _ ->
                            NoOp
            )


main : Program () Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , subscriptions = subscriptions
        , view = view
        }


view : Model -> Html Msg
view model =
    div [ class "shell" ]
        [ viewSidebar model
        , Html.node "main" [ class "content" ]
            [ viewPageHeader model
            , case model.state of
                Loading ->
                    viewLoading

                Failed message ->
                    viewError message

                Ready snapshot ->
                    div []
                        [ viewErrorBanner model.error
                        , viewDashboard model snapshot
                        ]
            ]
        ]


viewSidebar : Model -> Html Msg
viewSidebar model =
    aside [ class "sidebar" ]
        [ div [ class "brand" ]
            [ img [ src "assets/tuf-badge.svg", alt "ASUS TUF", class "tuf-badge" ] []
            , div []
                [ div [ class "brand-name" ] [ text "ASUS TUF" ]
                , div [ class "brand-sub" ] [ text "System Control" ]
                ]
            ]
        , nav [ class "side-nav" ]
            [ div [ class "nav-label" ] [ text "Control" ]
            , sideNavButton model.page Overview "overview" "Overview"
            , sideNavButton model.page Appearance "display" "Display"
            , sideNavAnchor "keyboard" "Lighting" "keyboard"
            , sideNavAnchor "battery" "Battery" "battery"
            , sideNavAnchor "storage" "Resources" "resources"
            , sideNavAnchor "gpu" "GPU Mode" "gpu"
            , sideNavButton model.page Presets "presets" "Presets"
            ]
        , div [ class "sidebar-foot" ] (sidebarStatus model)
        ]


sideNavButton : Page -> Page -> String -> String -> Html Msg
sideNavButton current page icon label =
    button
        [ class ("side-nav-item" ++ activeClass (samePage current page))
        , onClick (GoToPage page)
        ]
        [ span [ class "nav-icon" ] [ svgIcon icon ]
        , span [ class "side-nav-label" ] [ text label ]
        ]


sideNavAnchor : String -> String -> String -> Html Msg
sideNavAnchor icon label sectionId =
    button
        [ class "side-nav-item"
        , onClick (GoToSection Overview sectionId)
        ]
        [ span [ class "nav-icon" ] [ svgIcon icon ]
        , span [ class "side-nav-label" ] [ text label ]
        ]


sidebarStatus : Model -> List (Html Msg)
sidebarStatus model =
    case model.state of
        Ready snapshot ->
            [ div [ class "side-health-title" ] [ text "System health" ]
            , div [ class "side-health-grid" ]
                [ sideHealthMetric "CPU" (tempText snapshot.health.cpuTemp)
                , sideHealthMetric "GPU" (tempText snapshot.health.gpuTemp)
                , sideHealthMetric "Fan" (rpmText snapshot.health.fanRpm)
                , sideHealthMetric "Power" (powerText snapshot.health.powerWatts)
                , sideHealthMetric "RAM" (memoryPercentText snapshot.resources.memory)
                , sideHealthMetric "Disk" (storagePercentText snapshot.resources.storage)
                ]
            , div [ class "side-divider" ] []
            , div [ class "side-status" ]
                [ span [ class ("dot " ++ availabilityClass snapshot.capabilities.asusd) ] []
                , text
                    (if snapshot.capabilities.asusd then
                        "asusd connected"

                     else
                        "asusd unavailable"
                    )
                ]
            , div [ class "side-meta" ]
                [ text
                    (Maybe.withDefault "asusd unknown"
                        (Maybe.map (\asus -> "asusd " ++ asus.daemonVersion) snapshot.asus)
                    )
                ]
            , div [ class "side-meta" ] [ text ("kernel " ++ snapshot.system.kernel) ]
            , div [ class "side-meta" ]
                [ text
                    (capitalize snapshot.system.sessionType
                        ++ " · "
                        ++ snapshot.system.desktop
                    )
                ]
            ]

        _ ->
            [ div [ class "side-status" ]
                [ span [ class "dot" ] []
                , text "Connecting…"
                ]
            ]


sideHealthMetric : String -> String -> Html Msg
sideHealthMetric label value =
    div [ class "side-health-metric" ]
        [ span [] [ text label ]
        , span [ class "side-health-value" ] [ text value ]
        ]


viewPageHeader : Model -> Html Msg
viewPageHeader model =
    header [ class "page-head" ]
        [ div [ class "page-intro" ]
            [ div [ class "eyebrow" ] [ text "TUF command center" ]
            , h1 [] [ text (pageTitle model.page) ]
            , p [ class "subtitle" ] [ text (pageSubtitle model.page) ]
            ]
        , div [ class "actions" ]
            [ div [ class "live-pill" ]
                [ span [ class "pulse" ] []
                , text "Live sync"
                ]
            , if model.busy then
                span [ class "busy" ] [ text "Applying" ]

              else
                text ""
            , button
                [ class "button"
                , onClick Reload
                , attribute "aria-label" "Refresh system state"
                ]
                [ span [ class "icon" ] [ svgIcon "refresh" ]
                , text "Refresh"
                ]
            ]
        ]


pageTitle : Page -> String
pageTitle page =
    case page of
        Overview ->
            "Overview"

        Appearance ->
            "Display & Appearance"

        Presets ->
            "Profiles & Presets"


pageSubtitle : Page -> String
pageSubtitle page =
    case page of
        Overview ->
            "The machine at a glance, with the controls you change most."

        Appearance ->
            "Screen, wallpaper, lock screen, themes, and night light."

        Presets ->
            "One-click modes and automatic AC/battery profile switching."


samePage : Page -> Page -> Bool
samePage left right =
    case ( left, right ) of
        ( Overview, Overview ) ->
            True

        ( Appearance, Appearance ) ->
            True

        ( Presets, Presets ) ->
            True

        _ ->
            False


viewLoading : Html Msg
viewLoading =
    div [ class "card" ]
        [ h2 [] [ text "Reading system state" ]
        , p [ class "muted" ]
            [ text "Connecting to asusd, the KDE display service, and the battery." ]
        ]


viewError : String -> Html Msg
viewError message =
    div [ class "card error" ]
        [ h2 [] [ text "Something went wrong" ]
        , p [] [ text message ]
        , button [ class "button", onClick Reload ] [ text "Try again" ]
        ]


viewErrorBanner : Maybe String -> Html Msg
viewErrorBanner maybeError =
    case maybeError of
        Nothing ->
            text ""

        Just message ->
            div [ class "card error" ]
                [ h2 [] [ text "Last action failed" ]
                , p [] [ text message ]
                ]


viewDashboard : Model -> Snapshot -> Html Msg
viewDashboard model snapshot =
    div [ class "page-body" ]
        [ div [ class "system-strip" ]
            [ span [ class "sys-pill product" ] [ text (productName snapshot.system.product) ]
            , span [ class "sys-pill" ] [ text snapshot.system.os ]
            , span [ class "sys-pill" ]
                [ text (capitalize snapshot.system.sessionType ++ " · " ++ snapshot.system.desktop) ]
            , span [ class "sys-pill mono" ] [ text ("kernel " ++ snapshot.system.kernel) ]
            ]
        , case model.page of
            Overview ->
                viewOverview model snapshot

            Appearance ->
                viewDisplaySection snapshot

            Presets ->
                viewPresets model snapshot
        ]


viewOverview : Model -> Snapshot -> Html Msg
viewOverview model snapshot =
    div [ class "overview" ]
        [ div [ class "overview-col" ]
            [ div [ id "profiles", class "anchor" ]
                [ Html.Lazy.lazy profileCard snapshot.asus ]
            , div [ id "battery", class "anchor" ]
                [ Html.Lazy.lazy batteryCard snapshot.battery ]
            , div [ id "resources", class "anchor" ]
                [ Html.Lazy.lazy resourcesCard snapshot.resources ]
            , Html.Lazy.lazy2 healthCard snapshot.health model.healthHistory
            , div [ id "charge", class "anchor" ]
                [ Html.Lazy.lazy chargeCard snapshot.asus ]
            , div [ id "detected", class "anchor" ]
                [ Html.Lazy.lazy capabilityCard snapshot.capabilities ]
            ]
        , div [ class "overview-col main" ]
            [ div [ id "keyboard", class "anchor" ]
                [ keyboardCard model snapshot.asus ]
            , div [ id "gpu", class "anchor" ]
                [ Html.Lazy.lazy gpuCard (Maybe.andThen .dgpu snapshot.asus) ]
            , Html.Lazy.lazy warningsCard snapshot.capabilities.warnings
            ]
        ]


healthCard : SystemHealth -> List HealthSample -> Html Msg
healthCard health history =
    card "System Health"
        [ div [ class "health-grid" ]
            [ healthMetric "CPU" (tempText health.cpuTemp) (List.map .cpuTemp history)
            , healthMetric "GPU" (tempText health.gpuTemp) (List.map .gpuTemp history)
            , healthMetric "Fan" (rpmText health.fanRpm) []
            , healthMetric "Battery power" (powerText health.powerWatts) []
            ]
        , div [ class "muted small health-note" ]
            [ text "Rolling 2-minute history · 40 samples" ]
        ]


healthMetric : String -> String -> List (Maybe Float) -> Html Msg
healthMetric label value samples =
    div [ class "health-metric" ]
        [ div [ class "health-metric-head" ]
            [ span [ class "health-label" ] [ text label ]
            , span [ class "health-value" ] [ text value ]
            ]
        , if List.length samples < 2 then
            div [ class "sparkline-empty" ] []

          else
            sparkline samples
        ]


sparkline : List (Maybe Float) -> Html Msg
sparkline samples =
    div [ class "sparkline" ]
        (samples
            |> List.reverse
            |> List.map
                (\sample ->
                    div
                        [ class ("spark-bar " ++ tempTone sample)
                        , style "height" (sparkHeight sample)
                        ]
                        []
                )
        )


tempTone : Maybe Float -> String
tempTone maybeTemp =
    case maybeTemp of
        Just temp ->
            if temp >= 82 then
                "tone-hot"

            else if temp >= 65 then
                "tone-warm"

            else
                "tone-cool"

        Nothing ->
            ""


sparkHeight : Maybe Float -> String
sparkHeight maybeTemp =
    case maybeTemp of
        Nothing ->
            "3%"

        Just temp ->
            String.fromFloat (8 + 92 * clamp 0 1 ((temp - 30) / 70)) ++ "%"


tempText : Maybe Float -> String
tempText maybeTemp =
    case maybeTemp of
        Just temp ->
            String.fromInt (round temp) ++ " °C"

        Nothing ->
            "—"


rpmText : Maybe Int -> String
rpmText maybeRpm =
    case maybeRpm of
        Just rpm ->
            String.fromInt rpm ++ " RPM"

        Nothing ->
            "—"


powerText : Maybe Float -> String
powerText maybePower =
    case maybePower of
        Just power ->
            String.fromInt (round power) ++ " W"

        Nothing ->
            "—"


resourcesCard : ResourcesState -> Html Msg
resourcesCard resources =
    card "Memory & storage"
        (memoryBlock resources.memory ++ storageBlocks resources.storage)


memoryBlock : Maybe MemoryState -> List (Html Msg)
memoryBlock maybeMemory =
    case maybeMemory of
        Nothing ->
            [ div [ class "resource-empty" ] [ text "Memory information unavailable" ] ]

        Just memory ->
            [ div [ class "resource-block" ]
                [ div [ class "resource-head" ]
                    [ span [ class "resource-name" ] [ text "Memory" ]
                    , span [ class "resource-value" ]
                        [ text
                            (formatBytes memory.usedBytes
                                ++ " / "
                                ++ formatBytes memory.totalBytes
                            )
                        ]
                    ]
                , resourceMeter "memory" (resourcePercent memory.usedBytes memory.totalBytes)
                , div [ class "resource-meta" ]
                    [ span [] [ text (formatBytes memory.availableBytes ++ " available") ]
                    , if memory.swapTotalBytes > 0 then
                        span []
                            [ text
                                ("Swap "
                                    ++ formatBytes memory.swapUsedBytes
                                    ++ " / "
                                    ++ formatBytes memory.swapTotalBytes
                                )
                            ]

                      else
                        text ""
                    ]
                ]
            ]


storageBlocks : List StorageVolume -> List (Html Msg)
storageBlocks volumes =
    if List.isEmpty volumes then
        [ div [ class "resource-empty" ] [ text "Storage information unavailable" ] ]

    else
        List.map storageBlock volumes


storageBlock : StorageVolume -> Html Msg
storageBlock volume =
    div [ class "resource-block" ]
        [ div [ class "resource-head" ]
            [ div [ class "resource-title" ]
                [ span [ class "resource-name" ] [ text volume.name ]
                , span [ class "resource-mount" ] [ text volume.mount ]
                ]
            , span [ class "resource-value" ]
                [ text
                    (formatBytes volume.usedBytes
                        ++ " / "
                        ++ formatBytes volume.totalBytes
                    )
                ]
            ]
        , resourceMeter "storage" (resourcePercent volume.usedBytes volume.totalBytes)
        , div [ class "resource-meta" ]
            [ span [] [ text (formatBytes volume.freeBytes ++ " free") ] ]
        ]


resourceMeter : String -> Int -> Html Msg
resourceMeter tone percent =
    div [ class "resource-track" ]
        [ div
            [ class ("resource-fill " ++ tone)
            , style "width" (String.fromInt (clamp 0 100 percent) ++ "%")
            ]
            []
        ]


resourcePercent : Int -> Int -> Int
resourcePercent used total =
    if total <= 0 then
        0

    else
        round (toFloat used / toFloat total * 100)


formatBytes : Int -> String
formatBytes bytes =
    let
        gib =
            toFloat bytes / 1073741824
    in
    if gib >= 1 then
        String.fromFloat (toFloat (round (gib * 10)) / 10) ++ " GB"

    else
        String.fromInt (round (toFloat bytes / 1048576)) ++ " MB"


memoryPercentText : Maybe MemoryState -> String
memoryPercentText maybeMemory =
    case maybeMemory of
        Just memory ->
            String.fromInt (resourcePercent memory.usedBytes memory.totalBytes) ++ "%"

        Nothing ->
            "—"


storagePercentText : List StorageVolume -> String
storagePercentText volumes =
    case rootVolume volumes of
        Just volume ->
            String.fromInt (resourcePercent volume.usedBytes volume.totalBytes) ++ "%"

        Nothing ->
            "—"


rootVolume : List StorageVolume -> Maybe StorageVolume
rootVolume volumes =
    case List.filter (\volume -> volume.mount == "/") volumes of
        volume :: _ ->
            Just volume

        [] ->
            List.head volumes


viewPresets : Model -> Snapshot -> Html Msg
viewPresets model snapshot =
    div [ class "presets-page" ]
        [ card "Quick modes"
            [ div [ class "profile-meta" ]
                [ span [ class "chip" ]
                    [ text
                        ("Current profile: "
                            ++ Maybe.withDefault "unknown"
                                (Maybe.map (\asus -> asus.profiles.currentLabel) snapshot.asus)
                        )
                    ]
                ]
            , div [ class "preset-grid" ]
                [ presetCard model.busy
                    "Gaming"
                    "bolt"
                    [ "Performance profile"
                    , "Highest refresh rate"
                    , "Keyboard RGB on"
                    ]
                    "gaming"
                , presetCard model.busy
                    "Battery"
                    "battery"
                    [ "Quiet profile"
                    , "60 Hz display"
                    , "Keyboard RGB off"
                    , "Charge limit 80%"
                    ]
                    "battery"
                , presetCard model.busy
                    "Silent"
                    "moon"
                    [ "Quiet profile"
                    , "60 Hz display"
                    , "Keyboard RGB off"
                    , "Charge unchanged"
                    ]
                    "silent"
                ]
            , div [ class "card-foot" ]
                [ text "dGPU mode stays unchanged while it is read-only." ]
            ]
        , card "Profile automation"
            (case snapshot.asus of
                Nothing ->
                    [ muted "asusd is not available" ]

                Just asus ->
                    [ div [ class "auto-grid" ]
                        [ div [ class "auto-tile" ]
                            [ div [ class "label" ] [ text "On AC power" ]
                            , profileSelect asus.profiles.onAc asus.profiles.choices SetProfileOnAc
                            ]
                        , div [ class "auto-tile" ]
                            [ div [ class "label" ] [ text "On battery" ]
                            , profileSelect asus.profiles.onBattery asus.profiles.choices SetProfileOnBattery
                            ]
                        ]
                    , div [ class "card-foot" ]
                        [ text "asusd applies the matching profile when AC power changes." ]
                    ]
            )
        ]


presetCard : Bool -> String -> String -> List String -> String -> Html Msg
presetCard busy name icon points presetKey =
    div [ class "preset-card" ]
        [ div [ class "preset-icon" ] [ svgIcon icon ]
        , div [ class "preset-title" ] [ text name ]
        , ul [ class "preset-points" ]
            (List.map (\point -> li [] [ text point ]) points)
        , button
            [ class "button"
            , disabled busy
            , onClick (ApplyPreset presetKey)
            ]
            [ text
                (if busy then
                    "Applying…"

                 else
                    "Apply"
                )
            ]
        ]


profileSelect : Int -> List ProfileChoice -> (Int -> Msg) -> Html Msg
profileSelect current choices toMsg =
    select
        [ class "select"
        , value (String.fromInt current)
        , on "change"
            (Json.map
                (\raw -> toMsg (Maybe.withDefault current (String.toInt raw)))
                targetValue
            )
        ]
        (List.map
            (\choice ->
                option
                    [ value (String.fromInt choice.value)
                    , selected (choice.value == current)
                    ]
                    [ text choice.label ]
            )
            choices
        )


viewDisplaySection : Snapshot -> Html Msg
viewDisplaySection snapshot =
    div [ class "appearance-page" ]
        [ div [ class "appearance-row top" ]
            [ Html.Lazy.lazy displayCard snapshot.display
            , Html.Lazy.lazy nightLightCard snapshot.appearance.nightLight
            ]
        , div [ class "appearance-row middle" ]
            [ Html.Lazy.lazy wallpaperCard snapshot.appearance
            , Html.Lazy.lazy lockWallpaperCard snapshot.appearance
            ]
        , Html.Lazy.lazy themeCard snapshot.appearance
        , appearanceError snapshot.appearance.error
        ]


displayCard : DisplayState -> Html Msg
displayCard state =
    card "Display"
        [ div [ class "display-split" ]
            [ div [ class "display-monitor" ]
                (case state.error of
                    Just error ->
                        [ muted error ]

                    Nothing ->
                        if List.isEmpty state.outputs then
                            [ muted "No displays found" ]

                        else
                            List.map monitorOutput state.outputs
                )
            , brightnessPanel state
            ]
        ]


monitorOutput : DisplayOutput -> Html Msg
monitorOutput output =
    div [ class "monitor" ]
        [ div [ class "row" ]
            [ strong [] [ text output.name ]
            , text ("  " ++ output.currentMode)
            ]
        , div [ class "row muted small" ]
            [ text (String.fromInt (round (output.scale * 100)) ++ "% scale") ]
        , div [ class "row label" ] [ text "Refresh" ]
        , chips (List.map (refreshButton output) (refreshModes output))
        , div [ class "row label" ] [ text "Resolution" ]
        , select
            [ class "select"
            , value (Maybe.withDefault "" (Maybe.map .id (currentModeOf output)))
            , on "change" (Json.map (SetDisplayMode output.name) targetValue)
            ]
            (List.map (resolutionOption output) (resolutionModes output))
        , div [ class "row label" ] [ text "Scale" ]
        , chips (List.map (scaleButton output) [ 0.75, 1.0, 1.05, 1.25, 1.5, 1.75, 2.0 ])
        ]


currentModeOf : DisplayOutput -> Maybe DisplayMode
currentModeOf output =
    output.modes
        |> List.filter (\mode -> mode.name == output.currentMode)
        |> List.head


refreshModes : DisplayOutput -> List DisplayMode
refreshModes output =
    let
        matchesCurrentResolution mode =
            case currentModeOf output of
                Just current ->
                    mode.width == current.width && mode.height == current.height

                Nothing ->
                    True
    in
    output.modes
        |> List.filter matchesCurrentResolution
        |> List.sortWith (\left right -> compare right.refresh left.refresh)
        |> uniqueBy (\mode -> round mode.refresh)


resolutionModes : DisplayOutput -> List DisplayMode
resolutionModes output =
    let
        sorted =
            output.modes
                |> List.sortWith
                    (\left right ->
                        case compare (right.width * right.height) (left.width * left.height) of
                            EQ ->
                                compare right.refresh left.refresh

                            other ->
                                other
                    )
                |> uniqueBy (\mode -> ( mode.width, mode.height ))
    in
    case currentModeOf output of
        Just current ->
            if List.any (\mode -> sameResolution mode current) sorted then
                List.map
                    (\mode ->
                        if sameResolution mode current then
                            current

                        else
                            mode
                    )
                    sorted

            else
                current :: sorted

        Nothing ->
            sorted


sameResolution : DisplayMode -> DisplayMode -> Bool
sameResolution left right =
    left.width == right.width && left.height == right.height


uniqueBy : (a -> comparable) -> List a -> List a
uniqueBy key items =
    items
        |> List.foldl
            (\item (seen, result) ->
                let
                    value =
                        key item
                in
                if List.member value seen then
                    ( seen, result )

                else
                    ( value :: seen, item :: result )
            )
            ( [], [] )
        |> Tuple.second
        |> List.reverse


refreshButton : DisplayOutput -> DisplayMode -> Html Msg
refreshButton output mode =
    button
        [ class ("chip action" ++ activeClass (mode.name == output.currentMode))
        , onClick (SetDisplayMode output.name mode.id)
        ]
        [ text (String.fromInt (round mode.refresh) ++ " Hz") ]


resolutionOption : DisplayOutput -> DisplayMode -> Html Msg
resolutionOption output mode =
    let
        isCurrent =
            case currentModeOf output of
                Just current ->
                    current.width == mode.width && current.height == mode.height

                Nothing ->
                    False
    in
    option
        [ value mode.id, selected isCurrent ]
        [ text (String.fromInt mode.width ++ " × " ++ String.fromInt mode.height) ]


scaleButton : DisplayOutput -> Float -> Html Msg
scaleButton output scale =
    button
        [ class ("chip action" ++ activeClass (abs (output.scale - scale) < 0.001))
        , onClick (SetDisplayScale output.name scale)
        ]
        [ text (String.fromInt (round (scale * 100)) ++ "%") ]


brightnessPanel : DisplayState -> Html Msg
brightnessPanel state =
    case state.brightness of
        Nothing ->
            div [ class "brightness-panel" ]
                [ div [ class "panel-head" ]
                    [ span [] [ text "Brightness" ]
                    , span [ class "metric-inline" ] [ text "—" ]
                    ]
                , div [ class "muted small" ] [ text "PowerDevil brightness is unavailable." ]
                ]

        Just brightness ->
            div [ class "brightness-panel" ]
                [ div [ class "panel-head" ]
                    [ span [] [ text "Brightness" ]
                    , span [ class "metric-inline" ] [ text (String.fromInt brightness ++ "%") ]
                    ]
                , input
                    [ type_ "range"
                    , Html.Attributes.min "1"
                    , Html.Attributes.max "100"
                    , value (String.fromInt brightness)
                    , class "slider"
                    , onInput (\raw -> LiveBrightness (Maybe.withDefault brightness (String.toInt raw)))
                    ]
                    []
                , div [ class "row muted small" ] [ text "KDE PowerDevil · updates while dragging." ]
                ]


wallpaperCard : AppearanceState -> Html Msg
wallpaperCard appearance =
    card "Desktop wallpaper"
        [ wallpaperPreview appearance.currentWallpaperUrl
        , div [ class "row" ]
            [ button
                [ class "button small"
                , onClick (PickWallpaper DesktopWallpaper)
                ]
                [ text "Choose image…" ]
            ]
        , div [ class "row label" ]
            [ text ("Library · " ++ String.fromInt (List.length appearance.wallpapers)) ]
        , div [ class "wallpaper-grid" ]
            (List.map
                (wallpaperTile DesktopWallpaper appearance.currentWallpaper)
                (List.take 24 appearance.wallpapers)
            )
        , if List.length appearance.wallpapers > 24 then
            div [ class "muted small" ]
                [ text "Showing 24; use Choose image… for the rest." ]

          else
            text ""
        ]


lockWallpaperCard : AppearanceState -> Html Msg
lockWallpaperCard appearance =
    let
        preview =
            case ( appearance.lockWallpaperUrl, appearance.currentWallpaperUrl ) of
                ( Just url, _ ) ->
                    wallpaperPreview (Just url)

                ( Nothing, Just url ) ->
                    div []
                        [ wallpaperPreview (Just url)
                        , div [ class "muted small lock-note" ]
                            [ text "Currently using the desktop wallpaper." ]
                        ]

                ( Nothing, Nothing ) ->
                    wallpaperPreview Nothing
    in
    card "Lock screen"
        [ preview
        , div [ class "row" ]
            [ button
                [ class "button small"
                , onClick (PickWallpaper LockWallpaper)
                ]
                [ text "Choose separate image…" ]
            , case appearance.currentWallpaper of
                Just path ->
                    button
                        [ class "button small ghost"
                        , onClick (SetLockWallpaper path)
                        ]
                        [ text "Use desktop" ]

                Nothing ->
                    text ""
            ]
        , div [ class "row muted small" ] [ text "Applied the next time the screen locks." ]
        , div [ class "wallpaper-grid compact" ]
            (List.map
                (wallpaperTile LockWallpaper appearance.lockWallpaper)
                (List.take 8 appearance.wallpapers)
            )
        ]


wallpaperPreview : Maybe String -> Html Msg
wallpaperPreview maybeUrl =
    case maybeUrl of
        Just url ->
            img [ src url, alt "Wallpaper preview", class "wallpaper-hero" ] []

        Nothing ->
            div [ class "wallpaper-hero placeholder" ] [ text "No wallpaper detected" ]


wallpaperTile : WallpaperTarget -> Maybe String -> WallpaperItem -> Html Msg
wallpaperTile target current item =
    button
        [ class ("wallpaper-tile" ++ activeClass (Just item.path == current))
        , Html.Attributes.title item.name
        , onClick
            (case target of
                DesktopWallpaper ->
                    SetWallpaper item.path

                LockWallpaper ->
                    SetLockWallpaper item.path
            )
        ]
        [ case item.previewUrl of
            Just url ->
                img
                    [ src url
                    , alt item.name
                    , Html.Attributes.attribute "loading" "lazy"
                    ]
                    []

            Nothing ->
                span [ class "wallpaper-tile-empty" ] []
        , span [ class "wallpaper-name" ] [ text item.name ]
        ]


themeCard : AppearanceState -> Html Msg
themeCard appearance =
    card "Themes"
        [ div [ class "theme-grid" ]
            [ themeRow "Global theme"
                (namedSelect appearance.currentLookandfeel appearance.lookandfeel SetLookandfeel)
            , themeRow "Colour scheme"
                (stringSelect appearance.currentColorScheme appearance.colorSchemes SetColorScheme)
            , themeRow "Plasma style"
                (stringSelect appearance.currentDesktopTheme appearance.desktopThemes SetDesktopTheme)
            , themeRow "Icons"
                (stringSelect appearance.currentIconTheme appearance.iconThemes SetIconTheme)
            , themeRow "Cursors"
                (namedSelect appearance.currentCursorTheme appearance.cursorThemes SetCursorTheme)
            ]
        , div [ class "muted small theme-note" ]
            [ text "Changes apply immediately and can be changed back at any time." ]
        ]


themeRow : String -> Html Msg -> Html Msg
themeRow label control =
    div [ class "theme-row" ]
        [ span [ class "theme-label" ] [ text label ]
        , control
        ]


stringSelect : String -> List String -> (String -> Msg) -> Html Msg
stringSelect current items toMsg =
    select
        [ class "select"
        , value current
        , on "change" (Json.map toMsg targetValue)
        ]
        (List.map
            (\item ->
                option [ value item, selected (item == current) ] [ text item ]
            )
            items
        )


namedSelect : String -> List NamedId -> (String -> Msg) -> Html Msg
namedSelect current items toMsg =
    select
        [ class "select"
        , value current
        , on "change" (Json.map toMsg targetValue)
        ]
        (List.map
            (\item ->
                option [ value item.id, selected (item.id == current) ] [ text item.name ]
            )
            items
        )


nightLightCard : NightLightState -> Html Msg
nightLightCard night =
    let
        percent =
            (clamp 2500 6500 night.temperature - 2500) * 100 // 4000
    in
    card "Night light"
        [ div [ class "split-row" ]
            [ div []
                [ div [ class "big" ]
                    [ text
                        (if night.enabled then
                            "On"

                         else
                            "Off"
                        )
                    ]
                , div [ class "muted small" ] [ text (String.fromInt night.temperature ++ " K") ]
                ]
            , div [ class "row" ]
                [ button
                    [ class ("chip action" ++ activeClass night.enabled)
                    , onClick (SetNightLight True night.temperature)
                    ]
                    [ text "On" ]
                , button
                    [ class ("chip action" ++ activeClass (not night.enabled))
                    , onClick (SetNightLight False night.temperature)
                    ]
                    [ text "Off" ]
                ]
            ]
        , div [ class "night-scale" ]
            [ div [ class "night-marker", style "left" (String.fromInt percent ++ "%") ] [] ]
        , div [ class "night-labels" ]
            [ span [] [ text "Warm" ]
            , span [] [ text "Cool" ]
            ]
        , input
            [ type_ "range"
            , Html.Attributes.min "2500"
            , Html.Attributes.max "6500"
            , Html.Attributes.step "100"
            , value (String.fromInt night.temperature)
            , class "slider"
            , on "change" (Json.map (LiveNightLight night.enabled) targetValue)
            ]
            []
        , div [ class "muted small" ] [ text "Applies through KWin Night Color." ]
        ]


appearanceError : Maybe String -> Html Msg
appearanceError maybeError =
    case maybeError of
        Nothing ->
            text ""

        Just message ->
            div [ class "notice warn" ] [ text message ]


profileCard : Maybe AsusState -> Html Msg
profileCard maybeAsus =
    card "Performance profile"
        (case maybeAsus of
            Nothing ->
                [ muted "asusd is not available" ]

            Just asus ->
                [ div [ class "profile-hero" ]
                    [ div []
                        [ span [ class "profile-hero-label" ] [ text "Current mode" ]
                        , div [ class "big" ] [ text asus.profiles.currentLabel ]
                        ]
                    , span [ class "muted small" ] [ text ("asusd " ++ asus.daemonVersion) ]
                    ]
                , div [ class "profile-meta" ]
                    [ span [ class "chip" ] [ text ("On AC: " ++ asus.profiles.onAcLabel) ]
                    , span [ class "chip" ] [ text ("Battery: " ++ asus.profiles.onBatteryLabel) ]
                    ]
                , div [ class "segmented" ]
                    (List.map (profileChoiceButton asus.profiles.current) asus.profiles.choices)
                , div [ class "card-foot" ]
                    [ text "Managed by asusd · applies immediately." ]
                ]
        )


profileChoiceButton : Int -> ProfileChoice -> Html Msg
profileChoiceButton current choice =
    let
        active =
            choice.value == current
    in
    button
        [ class ("segment" ++ activeClass active)
        , onClick (SetProfile choice.value)
        ]
        [ span [] [ text choice.label ]
        , if active then
            span [ class "segment-dot" ] []

          else
            text ""
        ]


keyboardCard : Model -> Maybe AsusState -> Html Msg
keyboardCard model maybeAsus =
    card "Keyboard RGB"
        (case Maybe.andThen .aura maybeAsus of
            Nothing ->
                [ muted "Aura is not available" ]

            Just aura ->
                let
                    base =
                        auraRequest aura

                    target =
                        model.colourTarget

                    ( red, green, blue ) =
                        currentColour target model
                in
                [ div [ class "profile-hero" ]
                    [ div []
                        [ span [ class "profile-hero-label" ] [ text "Active effect" ]
                        , div [ class "big" ] [ text aura.modeLabel ]
                        ]
                    , div [ class "row muted small" ]
                        [ colourSwatch aura.colour1
                        , text (aura.speed ++ " · " ++ aura.direction)
                        ]
                    ]
                , keyboardScene aura
                , div [ class "row label" ] [ text "Effect presets" ]
                , chips (List.map (auraModeButton base aura.mode) aura.modes)
                , div [ class "keyboard-controls" ]
                    [ controlBlock "Speed" (chips (List.map (speedButton base aura.speed) [ "Low", "Med", "High" ]))
                    , controlBlock "Direction" (chips (List.map (directionButton base aura.direction) [ "Left", "Right" ]))
                    , controlBlock "Brightness" (chips (List.map (brightnessButton base aura.brightness) (List.range 0 3)))
                    ]
                , div [ class "row label" ] [ text "Colour calibration" ]
                , div [ class "colour-editor" ]
                    [ div [ class "colour-preview", style "background" (previewGradient aura target ( red, green, blue )) ] []
                    , div [ class "colour-head" ]
                        [ div [ class "colour-tabs" ]
                            [ colourTab Primary "Primary" target
                            , colourTab Secondary "Secondary" target
                            ]
                        , span [ class "colour-hex" ] [ text (hexOf [ red, green, blue ]) ]
                        ]
                    , rgbSliders target ( red, green, blue )
                    , div [ class "preset-row" ] (List.map (presetSwatch target) colourPresets)
                    , div [ class "muted small" ]
                        [ text
                            (if sameTarget target Secondary then
                                "Secondary is used by the Breathe effect."

                             else
                                "Primary is used by Static, Breathe, and Pulse."
                            )
                        ]
                    , if aura.mode == 2 || aura.mode == 3 then
                        div [ class "muted small" ] [ text "Rainbow effects ignore the selected colours." ]

                      else
                        text ""
                    ]
                ]
        )


keyboardScene : AuraState -> Html Msg
keyboardScene aura =
    div
        [ class "keyboard-scene"
        , style "color" (rgbString aura.colour1)
        , on "pointerdown" (Json.map SwipeStart (Json.field "clientX" Json.float))
        , on "pointerup" (Json.map SwipeEnd (Json.field "clientX" Json.float))
        , on "pointercancel" (Json.succeed SwipeCancel)
        ]
        [ button
            [ class "keyboard-arrow left"
            , onClick (CycleEffect -1)
            , Html.Attributes.title "Previous effect"
            ]
            [ text "‹" ]
        , div [ class "keyboard-3d" ]
            (List.map keyboardRow keyboardLayout)
        , button
            [ class "keyboard-arrow right"
            , onClick (CycleEffect 1)
            , Html.Attributes.title "Next effect"
            ]
            [ text "›" ]
        , div [ class "keyboard-hint" ]
            [ text "Swipe or use ‹ › to change effect" ]
        ]


keyboardLayout : List (List Float)
keyboardLayout =
    [ [ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1 ]
    , [ 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2 ]
    , [ 1.5, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1.5 ]
    , [ 1.8, 1, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.2 ]
    , [ 2.4, 1, 1, 1, 1, 1, 1, 1, 1, 1, 2.6 ]
    , [ 1.3, 1.3, 1.3, 6, 1.3, 1.3, 1, 1, 1, 1 ]
    ]


keyboardRow : List Float -> Html Msg
keyboardRow keys =
    div [ class "keyboard-row" ]
        (List.map
            (\width ->
                div
                    [ class "key"
                    , style "flex-grow" (String.fromFloat width)
                    ]
                    []
            )
            keys
        )


cycleEffect : Int -> Model -> ( Model, Cmd Msg )
cycleEffect direction model =
    case currentAura model of
        Just aura ->
            case aura.modes of
                [] ->
                    ( model, Cmd.none )

                modes ->
                    let
                        currentIndex =
                            modes
                                |> List.indexedMap Tuple.pair
                                |> List.filter (\( _, mode ) -> mode.id == aura.mode)
                                |> List.head
                                |> Maybe.map Tuple.first
                                |> Maybe.withDefault 0

                        nextIndex =
                            modBy (List.length modes) (currentIndex + direction)

                        nextMode =
                            List.drop nextIndex modes
                                |> List.head
                                |> Maybe.withDefault { id = aura.mode, label = aura.modeLabel }

                        base =
                            auraRequest aura

                        request =
                            { base | mode = nextMode.id }
                    in
                    ( updateAura request model, Api.setAuraLive request )

        Nothing ->
            ( model, Cmd.none )


batteryCard : Maybe BatteryState -> Html Msg
batteryCard maybeBattery =
    card "Battery"
        (case maybeBattery of
            Nothing ->
                [ muted "No battery found" ]

            Just battery ->
                let
                    healthText =
                        case battery.health of
                            Just health ->
                                formatPercent health

                            Nothing ->
                                "unknown"

                    cyclesText =
                        case battery.cycles of
                            Just cycles ->
                                String.fromInt cycles ++ " cycles"

                            Nothing ->
                                "Cycles unknown"

                    activeStatus =
                        let
                            status =
                                String.toLower battery.status
                        in
                        status == "charging" || status == "full"

                    capacity =
                        clamp 0 100 battery.capacity
                in
                [ div [ class "battery-head" ]
                    [ div []
                        [ span [ class "profile-hero-label" ] [ text "Charge level" ]
                        , div [ class "big" ] [ text (String.fromInt capacity ++ "%") ]
                        ]
                    , span
                        [ class
                            ("battery-status"
                                ++ (if activeStatus then
                                        ""

                                    else
                                        " idle"
                                   )
                            )
                        ]
                        [ text battery.status ]
                    ]
                , div [ class "battery-meter" ]
                    [ div [ class "battery-track" ]
                        [ div
                            [ class "battery-fill"
                            , style "width" (String.fromInt capacity ++ "%")
                            ]
                            []
                        ]
                    ]
                , div [ class "battery-meta" ]
                    [ span [] [ text ("Health " ++ healthText) ]
                    , span [] [ text cyclesText ]
                    ]
                ]
        )


chargeCard : Maybe AsusState -> Html Msg
chargeCard maybeAsus =
    card "Charge"
        (case maybeAsus of
            Nothing ->
                [ muted "asusd is not available" ]

            Just asus ->
                [ div [ class "card-title-row" ]
                    [ div []
                        [ span [ class "profile-hero-label" ] [ text "Kernel threshold" ]
                        , div [ class "big" ]
                            [ text
                                (Maybe.withDefault "unknown"
                                    (Maybe.map (\val -> String.fromInt val ++ "%") asus.chargeThreshold)
                                )
                            ]
                        ]
                    , span [ class "chip" ] [ text "Writable" ]
                    ]
                , div [ class "segmented" ]
                    (List.map (chargeLimitButton asus.chargeThreshold) [ 100, 80, 60 ])
                , div [ class "card-foot" ]
                    [ text
                        ("Firmware mode: "
                            ++ Maybe.withDefault "unknown" (Maybe.map .currentLabel asus.charge)
                            ++ " · read-only"
                        )
                    ]
                ]
        )


chargeLimitButton : Maybe Int -> Int -> Html Msg
chargeLimitButton current value =
    let
        active =
            Just value == current
    in
    button
        [ class ("segment" ++ activeClass active)
        , onClick (SetChargeLimit value)
        ]
        [ span [] [ text (String.fromInt value ++ "%") ]
        , if active then
            span [ class "segment-dot" ] []

          else
            text ""
        ]


gpuCard : Maybe ArmouryAttr -> Html Msg
gpuCard maybeAttr =
    card "GPU Architecture"
        (case maybeAttr of
            Nothing ->
                [ muted "Not available on this machine" ]

            Just attr ->
                let
                    dgpuEnabled =
                        attr.current == 0
                in
                [ div [ class "card-title-row" ]
                    [ div [ class "big" ] [ text ("GPU controller: " ++ attr.currentLabel) ]
                    , span [ class "muted small" ] [ text "dGPU" ]
                    ]
                , div [ class "row" ]
                    [ span [ class "chip ok" ] [ text "Integrated GPU" ]
                    , span
                        [ class
                            (if dgpuEnabled then
                                "chip ok"

                             else
                                "chip off"
                            )
                        ]
                        [ text "dGPU" ]
                    , span [ class "chip off" ] [ text "Read-only" ]
                    ]
                , div [ class "muted small" ]
                    [ text
                        (if dgpuEnabled then
                            "Direct dGPU mode active · reboot required to switch · M3."

                         else
                            "dGPU disabled · reboot required to switch · M3."
                        )
                    ]
                ]
        )


capabilityCard : Capabilities -> Html Msg
capabilityCard capabilities =
    card "Hardware Detection / Services"
        [ div [ class "service-grid" ]
            [ service "asusd-daemon" capabilities.asusd
            , service "aura-service" capabilities.aura
            , service "kde-display" capabilities.kscreen
            , service "power-profiles" capabilities.powerProfilesDaemon
            ]
        ]


service : String -> Bool -> Html Msg
service label available =
    div [ class "service-item" ]
        [ span [ class ("dot " ++ availabilityClass available) ] []
        , span [] [ text label ]
        ]


warningsCard : List String -> Html Msg
warningsCard warnings =
    if List.isEmpty warnings then
        text ""

    else
        card "Notices" (List.map (\warning -> div [ class "row warn" ] [ text warning ]) warnings)


card : String -> List (Html msg) -> Html msg
card title children =
    div [ class "card" ]
        (h2 [] [ text title ] :: children)


row : String -> Html msg
row value =
    div [ class "row" ] [ text value ]


muted : String -> Html msg
muted value =
    div [ class "muted" ] [ text value ]


chips : List (Html msg) -> Html msg
chips children =
    div [ class "chips" ] children


controlBlock : String -> Html msg -> Html msg
controlBlock label content =
    div [ class "control-block" ]
        [ div [ class "row label" ] [ text label ]
        , content
        ]


availabilityClass : Bool -> String
availabilityClass available =
    if available then
        "ok"

    else
        "off"


capitalize : String -> String
capitalize value =
    case String.uncons value of
        Just ( first, rest ) ->
            String.fromChar (Char.toUpper first) ++ rest

        Nothing ->
            value


productName : String -> String
productName value =
    value
        |> String.split "_"
        |> List.head
        |> Maybe.withDefault value


svgIcon : String -> Html msg
svgIcon name =
    Svg.svg
        [ SvgAttr.viewBox "0 0 24 24"
        , SvgAttr.fill "none"
        , SvgAttr.stroke "currentColor"
        , SvgAttr.strokeWidth "1.7"
        , SvgAttr.strokeLinecap "round"
        , SvgAttr.strokeLinejoin "round"
        , attribute "aria-hidden" "true"
        ]
        (List.map
            (\path -> Svg.path [ SvgAttr.d path ] [])
            (iconPaths name)
        )


iconPaths : String -> List String
iconPaths name =
    case name of
        "overview" ->
            [ "M4 4h6v6H4z", "M14 4h6v6h-6z", "M4 14h6v6H4z", "M14 14h6v6h-6z" ]

        "display" ->
            [ "M3 5h18v11H3z", "M8 20h8", "M12 16v4" ]

        "keyboard" ->
            [ "M3 6h18v11H3z"
            , "M6.5 10h.01"
            , "M9.5 10h.01"
            , "M12.5 10h.01"
            , "M15.5 10h.01"
            , "M18 10h.01"
            , "M7 14h10"
            ]

        "battery" ->
            [ "M4 8h13v8H4z", "M17 10h2.5v4H17z", "M7 11v2", "M10 11v2", "M13 11v2" ]

        "storage" ->
            [ "M4 5h16v6H4z", "M4 13h16v6H4z", "M8 8h.01", "M8 16h.01" ]

        "gpu" ->
            [ "M7 7h10v10H7z"
            , "M10 10h4v4h-4z"
            , "M9 3v3"
            , "M15 3v3"
            , "M9 18v3"
            , "M15 18v3"
            , "M3 9h3"
            , "M3 15h3"
            , "M18 9h3"
            , "M18 15h3"
            ]

        "presets" ->
            [ "M4 7h16", "M8 4v6", "M4 12h16", "M16 9v6", "M4 17h16", "M11 14v6" ]

        "refresh" ->
            [ "M20 11a8 8 0 1 0-2.4 6.6", "M20 4v7h-7" ]

        "bolt" ->
            [ "M13 2 5 13h6l-1 9 8-11h-6z" ]

        "moon" ->
            [ "M20 14.5A8 8 0 0 1 9.5 4a8 8 0 1 0 10.5 10.5z" ]

        _ ->
            [ "M4 12h16" ]


colourSwatch : List Int -> Html msg
colourSwatch rgb =
    span [ class "swatch", style "background-color" (rgbString rgb) ] []


rgbString : List Int -> String
rgbString rgb =
    "rgb("
        ++ String.fromInt (channel 0 rgb)
        ++ ", "
        ++ String.fromInt (channel 1 rgb)
        ++ ", "
        ++ String.fromInt (channel 2 rgb)
        ++ ")"


channel : Int -> List Int -> Int
channel index rgb =
    Maybe.withDefault 0 (List.head (List.drop index rgb))


formatPercent : Float -> String
formatPercent value =
    String.fromInt (round value) ++ "%"


auraRequest : AuraState -> AuraRequest
auraRequest aura =
    { mode = aura.mode
    , colour1 = aura.colour1
    , colour2 = aura.colour2
    , speed = aura.speed
    , direction = aura.direction
    , brightness = aura.brightness
    }


auraModeButton : AuraRequest -> Int -> AuraMode -> Html Msg
auraModeButton base current mode =
    button
        [ class ("chip action" ++ activeClass (mode.id == current))
        , onClick (SetAura { base | mode = mode.id })
        ]
        [ text mode.label ]


speedButton : AuraRequest -> String -> String -> Html Msg
speedButton base current speed =
    button
        [ class ("chip action" ++ activeClass (speed == current))
        , onClick (SetAura { base | speed = speed })
        ]
        [ text speed ]


directionButton : AuraRequest -> String -> String -> Html Msg
directionButton base current direction =
    button
        [ class ("chip action" ++ activeClass (direction == current))
        , onClick (SetAura { base | direction = direction })
        ]
        [ text direction ]


brightnessButton : AuraRequest -> Int -> Int -> Html Msg
brightnessButton base current level =
    button
        [ class ("chip action" ++ activeClass (level == current))
        , onClick (SetAura { base | brightness = level })
        ]
        [ text (brightnessLabel level) ]


brightnessLabel : Int -> String
brightnessLabel level =
    case level of
        0 ->
            "Off"

        1 ->
            "Low"

        2 ->
            "Med"

        3 ->
            "High"

        _ ->
            String.fromInt level


activeClass : Bool -> String
activeClass active =
    if active then
        " active"

    else
        ""


commitColour : Model -> AuraState -> ColourTarget -> ( Int, Int, Int ) -> ( Model, Cmd Msg )
commitColour model aura target ( red, green, blue ) =
    let
        base =
            auraRequest aura

        request =
            case target of
                Primary ->
                    { base | colour1 = [ red, green, blue ] }

                Secondary ->
                    { base | colour2 = [ red, green, blue ] }

        updated =
            updateAura request model
    in
    ( { updated | error = Nothing }, Api.setAuraLive request )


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


tupleToList : ( Int, Int, Int ) -> List Int
tupleToList ( red, green, blue ) =
    [ red, green, blue ]


sameTarget : ColourTarget -> ColourTarget -> Bool
sameTarget left right =
    case ( left, right ) of
        ( Primary, Primary ) ->
            True

        ( Secondary, Secondary ) ->
            True

        _ ->
            False


colourTab : ColourTarget -> String -> ColourTarget -> Html Msg
colourTab value label current =
    button
        [ class ("colour-tab" ++ activeClass (sameTarget value current))
        , onClick (ChooseColourTarget value)
        ]
        [ text label ]


previewGradient : AuraState -> ColourTarget -> ( Int, Int, Int ) -> String
previewGradient aura target ( red, green, blue ) =
    if aura.mode == 1 then
        "linear-gradient(90deg, "
            ++ rgbString aura.colour1
            ++ " 0%, "
            ++ rgbString aura.colour1
            ++ " 45%, "
            ++ rgbString aura.colour2
            ++ " 55%, "
            ++ rgbString aura.colour2
            ++ " 100%)"

    else
        rgbString [ red, green, blue ]


rgbSliders : ColourTarget -> ( Int, Int, Int ) -> Html Msg
rgbSliders target ( red, green, blue ) =
    div [ class "rgb-sliders" ]
        [ rgbRow target 0 "R" red ( red, green, blue )
        , rgbRow target 1 "G" green ( red, green, blue )
        , rgbRow target 2 "B" blue ( red, green, blue )
        ]


rgbRow : ColourTarget -> Int -> String -> Int -> ( Int, Int, Int ) -> Html Msg
rgbRow target channelIndex label current ( red, green, blue ) =
    let
        ( low, high ) =
            case channelIndex of
                0 ->
                    ( rgbString [ 0, green, blue ], rgbString [ 255, green, blue ] )

                1 ->
                    ( rgbString [ red, 0, blue ], rgbString [ red, 255, blue ] )

                _ ->
                    ( rgbString [ red, green, 0 ], rgbString [ red, green, 255 ] )
    in
    div [ class "rgb-row" ]
        [ span [ class ("rgb-label channel-" ++ String.toLower label) ] [ text label ]
        , input
            [ type_ "range"
            , Html.Attributes.min "0"
            , Html.Attributes.max "255"
            , value (String.fromInt current)
            , class "rgb-slider"
            , style "background" ("linear-gradient(90deg, " ++ low ++ ", " ++ high ++ ")")
            , onInput (LiveColour target channelIndex)
            ]
            []
        , span [ class "rgb-value" ] [ text (String.fromInt current) ]
        ]


colourPresets : List ( String, ( Int, Int, Int ) )
colourPresets =
    [ ( "ASUS orange", ( 255, 66, 0 ) )
    , ( "Red", ( 255, 40, 40 ) )
    , ( "Green", ( 40, 220, 120 ) )
    , ( "Cyan", ( 0, 170, 255 ) )
    , ( "Blue", ( 70, 90, 255 ) )
    , ( "Purple", ( 160, 90, 255 ) )
    , ( "Pink", ( 255, 80, 180 ) )
    , ( "White", ( 255, 255, 255 ) )
    ]


presetSwatch : ColourTarget -> ( String, ( Int, Int, Int ) ) -> Html Msg
presetSwatch target ( name, ( red, green, blue ) ) =
    button
        [ class "preset-swatch"
        , style "background" (rgbString [ red, green, blue ])
        , Html.Attributes.title name
        , onClick (PresetColour target ( red, green, blue ))
        ]
        []


hexOf : List Int -> String
hexOf rgb =
    "#" ++ String.concat (List.map hexByte (List.take 3 rgb))


hexByte : Int -> String
hexByte value =
    let
        clamped =
            clamp 0 255 value
    in
    String.fromList
        [ hexDigit (clamped // 16)
        , hexDigit (modBy 16 clamped)
        ]


hexDigit : Int -> Char
hexDigit value =
    if value < 10 then
        Char.fromCode (48 + value)

    else
        Char.fromCode (87 + value)


hexToRgb : String -> List Int
hexToRgb hex =
    let
        cleaned =
            String.dropLeft 1 hex

        byte index =
            hexPair (String.slice (index * 2) (index * 2 + 2) cleaned)
    in
    [ byte 0, byte 1, byte 2 ]


hexPair : String -> Int
hexPair value =
    case String.toList value of
        [ high, low ] ->
            hexValue high * 16 + hexValue low

        _ ->
            0


hexValue : Char -> Int
hexValue char =
    case Char.toLower char of
        '0' ->
            0

        '1' ->
            1

        '2' ->
            2

        '3' ->
            3

        '4' ->
            4

        '5' ->
            5

        '6' ->
            6

        '7' ->
            7

        '8' ->
            8

        '9' ->
            9

        'a' ->
            10

        'b' ->
            11

        'c' ->
            12

        'd' ->
            13

        'e' ->
            14

        'f' ->
            15

        _ ->
            0
