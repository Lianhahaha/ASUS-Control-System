module Page.Performance exposing (view)

import Choices
import Format
import Html exposing (Html, div, span, text)
import Html.Attributes exposing (attribute, class, style)
import Html.Events exposing (on, onMouseLeave)
import Json.Decode as Json
import Model exposing (..)
import Svg
import Svg.Attributes as A
import Types exposing (..)
import Ui


view : Model -> Snapshot -> Html Msg
view model snapshot =
    div []
        [ Ui.section "Profile" (profileFields snapshot.asus)
        , Ui.section "Temperature" (temperature model snapshot.health)
        , Ui.section "Graphics" (graphics snapshot.asus)
        ]


profileFields : Maybe AsusState -> List (Html Msg)
profileFields maybeAsus =
    case maybeAsus of
        Nothing ->
            [ Ui.empty "Profiles need the asusd service, which isn't running." ]

        Just { profiles } ->
            [ Ui.field "Use now"
                "Until the power source changes"
                [ Choices.profile "Profile in use" profiles.current SetProfile profiles.choices ]
            , Ui.field "When plugged in"
                ""
                [ Choices.profile "Profile when plugged in" profiles.onAc SetProfileOnAc profiles.choices ]
            , Ui.field "On battery"
                ""
                [ Choices.profile "Profile on battery" profiles.onBattery SetProfileOnBattery profiles.choices ]
            ]


graphics : Maybe AsusState -> List (Html Msg)
graphics maybeAsus =
    case Maybe.map .dgpu maybeAsus of
        Nothing ->
            [ Ui.empty "Graphics status needs the asusd service, which isn't running." ]

        Just Nothing ->
            [ Ui.empty "This laptop doesn't report a switchable graphics chip." ]

        Just (Just attr) ->
            [ Ui.field "Dedicated GPU"
                "Can't be changed from this app yet"
                [ Ui.value
                    (if attr.current == 0 then
                        "Enabled"

                     else
                        "Disabled"
                    )
                ]
            ]



-- TEMPERATURE CHART


{-| The bridge polls every 3 s and the model keeps 40 samples, newest first.
-}
sampleCount : Int
sampleCount =
    40


secondsPerSample : Int
secondsPerSample =
    3


coolest : Float
coolest =
    30


hottest : Float
hottest =
    100


temperature : Model -> SystemHealth -> List (Html Msg)
temperature model health =
    let
        history =
            model.healthHistory
    in
    [ div [ class "chart-legend" ]
        [ series "cpu" "CPU" health.cpuTemp (List.filterMap .cpuTemp history)
        , series "gpu" "GPU" health.gpuTemp (List.filterMap .gpuTemp history)
        , div [ class "chart-fan" ] [ text ("Fan " ++ Format.orUnknown Format.rpm health.fanRpm) ]
        ]
    , div [ class "chart" ]
        (List.map gridLine [ 40, 60, 80, 100 ]
            ++ [ plot history
               , div
                    [ class "chart-hit"
                    , on "mousemove" (Json.map HoverSample sampleUnderPointer)
                    , onMouseLeave (HoverSample Nothing)
                    ]
                    []
               , hoverReadout model
               ]
        )
    , div [ class "chart-axis" ] [ span [] [ text "2 minutes ago" ], span [] [ text "Now" ] ]
    ]


series : String -> String -> Maybe Float -> List Float -> Html Msg
series key name current samples =
    div [ class "chart-series" ]
        [ span [ class ("chart-key " ++ key) ] []
        , span [] [ text name ]
        , span [ class "chart-now" ] [ text (Format.orUnknown Format.celsius current) ]
        , span [ class "chart-peak" ]
            [ text ("peak " ++ Format.orUnknown Format.celsius (List.maximum samples)) ]
        ]


gridLine : Float -> Html Msg
gridLine degrees =
    div [ class "chart-grid", style "top" (cssPercent (yOf degrees)) ]
        [ span [] [ text (String.fromInt (round degrees) ++ "°") ] ]


plot : List HealthSample -> Html Msg
plot history =
    Svg.svg
        [ A.viewBox "0 0 100 100"
        , A.preserveAspectRatio "none"
        , A.class "chart-plot"
        , attribute "role" "img"
        , attribute "aria-label" "CPU and GPU temperature over the last two minutes"
        ]
        [ line "gpu" (List.map .gpuTemp history)
        , line "cpu" (List.map .cpuTemp history)
        ]


line : String -> List (Maybe Float) -> Html Msg
line key samples =
    Svg.polyline
        [ A.class key
        , samples
            |> List.indexedMap
                (\index sample ->
                    Maybe.map
                        (\degrees -> String.fromFloat (xOf index) ++ "," ++ String.fromFloat (yOf degrees))
                        sample
                )
            |> List.filterMap identity
            |> String.join " "
            |> A.points
        ]
        []


hoverReadout : Model -> Html Msg
hoverReadout model =
    case
        model.hoveredSample
            |> Maybe.andThen
                (\index ->
                    List.drop index model.healthHistory
                        |> List.head
                        |> Maybe.map (Tuple.pair index)
                )
    of
        Nothing ->
            text ""

        Just ( index, sample ) ->
            div
                [ class
                    (if index < sampleCount // 2 then
                        "chart-hover flip"

                     else
                        "chart-hover"
                    )
                , style "left" (cssPercent (xOf index))
                ]
                [ div [ class "chart-tip" ]
                    [ tipRow "cpu" "CPU" sample.cpuTemp
                    , tipRow "gpu" "GPU" sample.gpuTemp
                    , div [ class "chart-ago" ]
                        [ text
                            (if index == 0 then
                                "Now"

                             else
                                String.fromInt (index * secondsPerSample) ++ " s ago"
                            )
                        ]
                    ]
                ]


tipRow : String -> String -> Maybe Float -> Html Msg
tipRow key name degrees =
    div [ class "chart-tip-row" ]
        [ span [ class ("chart-key " ++ key) ] []
        , span [ class "chart-now" ] [ text (Format.orUnknown Format.celsius degrees) ]
        , span [] [ text name ]
        ]


sampleUnderPointer : Json.Decoder (Maybe Int)
sampleUnderPointer =
    Json.map2
        (\x width ->
            if width <= 0 then
                Nothing

            else
                Just (clamp 0 (sampleCount - 1) (round ((1 - x / width) * toFloat (sampleCount - 1))))
        )
        (Json.field "offsetX" Json.float)
        (Json.at [ "target", "clientWidth" ] Json.float)


xOf : Int -> Float
xOf index =
    100 - toFloat index / toFloat (sampleCount - 1) * 100


yOf : Float -> Float
yOf degrees =
    100 * (1 - clamp 0 1 ((degrees - coolest) / (hottest - coolest)))


cssPercent : Float -> String
cssPercent amount =
    String.fromFloat amount ++ "%"
