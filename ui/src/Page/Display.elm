module Page.Display exposing (view)

import Choices
import Format
import Html exposing (Html, div)
import Model exposing (..)
import Screen
import Types exposing (..)
import Ui


view : Snapshot -> Html Msg
view snapshot =
    let
        outputs =
            List.filter .connected snapshot.display.outputs
    in
    div []
        ((case ( snapshot.display.error, outputs ) of
            ( Just error, _ ) ->
                [ Ui.section "Screens" [ Ui.empty error ] ]

            ( Nothing, [] ) ->
                [ Ui.section "Screens" [ Ui.empty "No connected screens were found." ] ]

            _ ->
                List.map outputSection outputs
         )
            ++ [ Ui.section "Brightness and colour"
                    [ Ui.field "Brightness"
                        ""
                        [ case snapshot.display.brightness of
                            Just brightness ->
                                Choices.brightness brightness

                            Nothing ->
                                Ui.value "Not available from KDE PowerDevil"
                        ]
                    , nightLight snapshot.appearance.nightLight
                    , warmth snapshot.appearance.nightLight
                    ]
               , Ui.section "Power"
                    [ Ui.field "Turn off screen when idle"
                        "Off keeps the screen on, and stops it dimming, however long you leave it"
                        [ Ui.switch "Turn off screen when idle"
                            snapshot.display.screenOffWhenIdle
                            (SetScreenOffWhenIdle (not snapshot.display.screenOffWhenIdle))
                        ]
                    ]
               ]
        )


outputSection : DisplayOutput -> Html Msg
outputSection output =
    Ui.section (outputName output.name)
        [ Ui.field "Refresh rate" "" [ Ui.choices "Refresh rate" (Screen.refreshChoices output) ]
        , Ui.field "Resolution"
            ""
            [ Ui.select "Resolution"
                (Maybe.withDefault "" (Maybe.map .id (Screen.currentMode output)))
                (List.map
                    (\mode ->
                        ( mode.id, String.fromInt mode.width ++ " × " ++ String.fromInt mode.height )
                    )
                    (Screen.resolutions output)
                )
                (SetDisplayMode output.name)
            ]
        , Ui.field "Scale"
            ""
            [ Ui.choices "Scale"
                (List.map
                    (\scale ->
                        { label = Format.percent (round (scale * 100))
                        , selected = abs (output.scale - scale) < 0.001
                        , onSelect = SetDisplayScale output.name scale
                        }
                    )
                    [ 0.75, 1, 1.05, 1.25, 1.5, 1.75, 2 ]
                )
            ]
        ]


outputName : String -> String
outputName connector =
    if String.startsWith "eDP" connector || String.startsWith "LVDS" connector then
        "Laptop screen"

    else
        "External screen (" ++ connector ++ ")"


nightLight : NightLightState -> Html Msg
nightLight state =
    Ui.field "Night light"
        "Warmer colours through KWin"
        [ Ui.switch "Night light" state.enabled (SetNightLight (not state.enabled) state.temperature) ]


warmth : NightLightState -> Html Msg
warmth state =
    Ui.field "Colour temperature"
        "Lower is warmer"
        [ Ui.slider
            { name = "Night light colour temperature"
            , min = 2500
            , max = 6500
            , step = 100
            , current = clamp 2500 6500 state.temperature
            , label = String.fromInt state.temperature ++ " K"
            , track = "linear-gradient(90deg,#ff9f46,#ffd3a1,#fff4ea)"
            , onDrag = DragNightLight
            , onRelease = Just (LiveNightLight state.enabled)
            }
        ]
