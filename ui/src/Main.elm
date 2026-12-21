module Main exposing (main)

import Api
import Browser
import Browser.Dom
import Browser.Events
import Decode
import Format
import Html exposing (..)
import Html.Attributes exposing (alt, attribute, class, disabled, id, src)
import Html.Events exposing (onClick)
import Icon exposing (Icon)
import Json.Decode as Json
import Model exposing (..)
import Page.Appearance
import Page.Battery
import Page.Display
import Page.Keyboard
import Page.Overview
import Page.Performance
import Page.System
import Page.Themes
import Task
import Theme
import Types exposing (..)


init : Json.Value -> ( Model, Cmd Msg )
init savedLook =
    ( { state = Loading
      , busy = True
      , error = Nothing
      , colourTarget = Primary
      , page = Overview
      , healthHistory = []
      , hoveredSample = Nothing
      , wallpaperTarget = DesktopWallpaper
      , memoryAppsOpen = False
      , look = Result.withDefault Theme.default (Json.decodeValue Theme.decoder savedLook)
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
            ( { model
                | state =
                    case model.state of
                        Ready _ ->
                            model.state

                        _ ->
                            Loading
                , busy = True
                , error = Nothing
              }
            , Api.requestSnapshot
            )

        SetWallpaper path ->
            ( { model | busy = True, error = Nothing }, Api.setWallpaper path )

        SetLockWallpaper path ->
            ( { model | busy = True, error = Nothing }, Api.setLockWallpaper path )

        SetLiveWallpaper path ->
            ( { model | busy = True, error = Nothing }, Api.setLiveWallpaper path )

        StartAsusd ->
            ( { model | busy = True, error = Nothing }, Api.startAsusd )

        StopLiveWallpaper ->
            ( { model | busy = True, error = Nothing }, Api.stopLiveWallpaper )

        PickLiveWallpaper ->
            ( { model | busy = True, error = Nothing }, Api.pickLiveWallpaper )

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

        SetLook look ->
            ( { model | look = look }, Api.setLook look )

        SetNightLight enabled temperature ->
            let
                updated =
                    updateNightLight enabled temperature model
            in
            ( { updated | error = Nothing }, Api.setNightLightLive enabled temperature )

        SetScreenOffWhenIdle enabled ->
            ( { model | busy = True, error = Nothing }, Api.setScreenOffWhenIdle enabled )

        ToggleMemoryApps ->
            ( { model | memoryAppsOpen = not model.memoryAppsOpen }, Cmd.none )

        SetDisplayMode output modeId ->
            ( { model | busy = True, error = Nothing }, Api.setDisplayMode output modeId )

        SetDisplayScale output scale ->
            ( { model | busy = True, error = Nothing }, Api.setDisplayScale output scale )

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
            ( { model | page = page, hoveredSample = Nothing }
            , Task.attempt (\_ -> NoOp) (Browser.Dom.setViewportOf contentId 0 0)
            )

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

        HoverSample sample ->
            ( { model | hoveredSample = sample }, Cmd.none )

        ChooseWallpaperTarget target ->
            ( { model | wallpaperTarget = target }, Cmd.none )

        DragNightLight raw ->
            -- Writing Night Color reconfigures KWin, so only move the slider
            -- here; LiveNightLight writes the value on release.
            case ( model.state, String.toInt raw ) of
                ( Ready snapshot, Just temperature ) ->
                    ( updateNightLight snapshot.appearance.nightLight.enabled temperature model
                    , Cmd.none
                    )

                _ ->
                    ( model, Cmd.none )

        DismissError ->
            ( { model | error = Nothing }, Cmd.none )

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

                Nothing ->
                    ( model, Cmd.none )


subscriptions : Model -> Sub Msg
subscriptions _ =
    Sub.batch
        [ Api.toElm GotMessage
        , Browser.Events.onKeyDown keyDecoder
        ]


{-| Ctrl+1 to Ctrl+8 open the pages in sidebar order. Ctrl+O and Ctrl+D stay as
shortcuts for Overview and Display.
-}
keyDecoder : Json.Decoder Msg
keyDecoder =
    Json.map2 Tuple.pair
        (Json.field "key" Json.string)
        (Json.field "ctrlKey" Json.bool)
        |> Json.andThen
            (\( key, ctrl ) ->
                case ( ctrl, pageForKey key ) of
                    ( True, Just page ) ->
                        Json.succeed (GoToPage page)

                    _ ->
                        Json.fail "not a shortcut"
            )


pageForKey : String -> Maybe Page
pageForKey key =
    case key of
        "o" ->
            Just Overview

        "d" ->
            Just Display

        _ ->
            String.toInt key
                |> Maybe.andThen (\number -> List.head (List.drop (number - 1) pages))
                |> Maybe.map .page


main : Program Json.Value Model Msg
main =
    Browser.element
        { init = init
        , update = update
        , subscriptions = subscriptions
        , view = view
        }



type alias Entry =
    { page : Page
    , name : String
    , icon : Icon
    }


pages : List Entry
pages =
    [ Entry Overview "Overview" Icon.Home
    , Entry Performance "Performance" Icon.Gauge
    , Entry Keyboard "Keyboard" Icon.Keyboard
    , Entry Display "Display" Icon.Monitor
    , Entry Appearance "Appearance" Icon.Picture
    , Entry Themes "Themes" Icon.Palette
    , Entry Battery "Battery" Icon.Battery
    , Entry System "System" Icon.Chip
    ]


contentId : String
contentId =
    "content"


view : Model -> Html Msg
view model =
    div [ class "shell" ]
        [ rail model.page
        , Html.main_ [ class "content", id contentId ]
            [ div [ class "page" ]
                (pageHead model
                    :: errorMessage model
                    :: (case model.state of
                            Loading ->
                                [ div [ class "fallback", attribute "role" "status" ]
                                    [ h2 [] [ text "Reading your laptop's settings" ]
                                    , p [] [ text "Connecting to asusd, KDE and the battery." ]
                                    ]
                                ]

                            Failed message ->
                                [ div [ class "fallback", attribute "role" "alert" ]
                                    [ h2 [] [ text "Couldn't read your laptop's settings" ]
                                    , p [] [ text message ]
                                    , button [ class "button", onClick Reload ] [ text "Try again" ]
                                    ]
                                ]

                            Ready snapshot ->
                                List.map notice snapshot.capabilities.warnings
                                    ++ [ pageBody model snapshot ]
                       )
                )
            ]
        ]


rail : Page -> Html Msg
rail current =
    div [ class "rail" ]
        [ div [ class "brand" ]
            [ img [ src "assets/tuf-mark.svg", alt "TUF" ] []
            , text "Control System"
            ]
        , nav [ attribute "aria-label" "Pages" ] (List.map (railButton current) pages)
        ]


railButton : Page -> Entry -> Html Msg
railButton current entry =
    button
        (onClick (GoToPage entry.page)
            :: (if entry.page == current then
                    [ attribute "aria-current" "page" ]

                else
                    []
               )
        )
        [ Icon.view entry.icon, text entry.name ]


pageHead : Model -> Html Msg
pageHead model =
    header [ class "page-head" ]
        [ h1 [] [ text (pageTitle model) ]
        , div [ class "page-head-actions" ]
            [ span [ class "applying", attribute "role" "status" ]
                [ text
                    (if model.busy then
                        "Applying…"

                     else
                        ""
                    )
                ]
            , button
                [ class "button quiet", disabled model.busy, onClick Reload ]
                [ Icon.view Icon.Refresh, text "Refresh" ]
            ]
        ]


{-| Overview is titled with the laptop itself.
-}
pageTitle : Model -> String
pageTitle model =
    case ( model.page, model.state ) of
        ( Overview, Ready snapshot ) ->
            Format.product snapshot.system.product

        _ ->
            pages
                |> List.filter (\entry -> entry.page == model.page)
                |> List.head
                |> Maybe.map .name
                |> Maybe.withDefault ""


pageBody : Model -> Snapshot -> Html Msg
pageBody model snapshot =
    case model.page of
        Overview ->
            Page.Overview.view model snapshot

        Performance ->
            Page.Performance.view model snapshot

        Keyboard ->
            Page.Keyboard.view model snapshot

        Display ->
            Page.Display.view snapshot

        Appearance ->
            Page.Appearance.view model snapshot

        Themes ->
            Page.Themes.view model snapshot

        Battery ->
            Page.Battery.view snapshot

        System ->
            Page.System.view model.memoryAppsOpen snapshot


errorMessage : Model -> Html Msg
errorMessage model =
    case ( model.state, model.error ) of
        ( Ready _, Just message ) ->
            div [ class "message error", attribute "role" "alert" ]
                [ Icon.view Icon.Warning
                , div [] [ h3 [] [ text "That change didn't apply" ], p [] [ text message ] ]
                , button
                    [ class "button quiet", attribute "aria-label" "Dismiss", onClick DismissError ]
                    [ Icon.view Icon.Close ]
                ]

        _ ->
            text ""


notice : String -> Html Msg
notice message =
    div [ class "message" ] [ Icon.view Icon.Warning, div [] [ text message ] ]
