module Main exposing (main)

import Api
import Browser
import Decode
import Html exposing (..)
import Html.Attributes exposing (class, style)
import Html.Events exposing (onClick)
import Json.Decode as Json
import Types exposing (..)


type alias Model =
    { state : LoadState }


type LoadState
    = Loading
    | Ready Snapshot
    | Failed String


type Msg
    = GotMessage Json.Value
    | Reload


init : () -> ( Model, Cmd Msg )
init _ =
    ( { state = Loading }, Api.requestSnapshot )


update : Msg -> Model -> ( Model, Cmd Msg )
update msg model =
    case msg of
        GotMessage value ->
            case Json.decodeValue (Json.field "kind" Json.string) value of
                Ok "snapshot" ->
                    case Json.decodeValue (Json.field "data" Decode.snapshot) value of
                        Ok snapshot ->
                            ( { model | state = Ready snapshot }, Cmd.none )

                        Err error ->
                            ( { model
                                | state =
                                    Failed
                                        ("Could not read the system snapshot: "
                                            ++ Json.errorToString error
                                        )
                              }
                            , Cmd.none
                            )

                Ok "error" ->
                    case Json.decodeValue (Json.field "message" Json.string) value of
                        Ok message ->
                            ( { model | state = Failed message }, Cmd.none )

                        Err error ->
                            ( { model | state = Failed (Json.errorToString error) }, Cmd.none )

                _ ->
                    ( { model | state = Failed "Unknown message from the Tauri bridge" }
                    , Cmd.none
                    )

        Reload ->
            ( { model | state = Loading }, Api.requestSnapshot )


subscriptions : Model -> Sub Msg
subscriptions _ =
    Api.toElm GotMessage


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
    div [ class "app" ]
        [ viewHeader
        , case model.state of
            Loading ->
                viewLoading

            Failed message ->
                viewError message

            Ready snapshot ->
                viewDashboard snapshot
        ]


viewHeader : Html Msg
viewHeader =
    header [ class "top" ]
        [ div []
            [ h1 [] [ text "ASUS Control System" ]
            , p [ class "subtitle" ]
                [ text "A centralized control center for ASUS laptops on Arch Linux" ]
            ]
        , button [ class "button", onClick Reload ] [ text "Refresh" ]
        ]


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


viewDashboard : Snapshot -> Html Msg
viewDashboard snapshot =
    div []
        [ div [ class "meta" ]
            [ span [ class ("dot " ++ availabilityClass snapshot.capabilities.asusd) ] []
            , text (snapshot.system.product ++ " · " ++ snapshot.system.os)
            , text (" · " ++ snapshot.system.sessionType)
            , text (" · kernel " ++ snapshot.system.kernel)
            ]
        , section [ class "grid" ]
            [ profileCard snapshot.asus
            , keyboardCard snapshot.asus
            , batteryCard snapshot.battery
            , displayCard snapshot.display
            , chargeCard snapshot.asus
            , armouryCard "GPU mode" (Maybe.andThen .dgpu snapshot.asus)
            , capabilityCard snapshot.capabilities
            , warningsCard snapshot.capabilities.warnings
            ]
        ]


profileCard : Maybe AsusState -> Html Msg
profileCard maybeAsus =
    card "Performance profile"
        (case maybeAsus of
            Nothing ->
                [ muted "asusd is not available" ]

            Just asus ->
                [ div [ class "big" ] [ text asus.profiles.currentLabel ]
                , row ("On AC: " ++ asus.profiles.onAcLabel)
                , row ("On battery: " ++ asus.profiles.onBatteryLabel)
                , chips (List.map (.label >> chip) asus.profiles.choices)
                ]
        )


keyboardCard : Maybe AsusState -> Html Msg
keyboardCard maybeAsus =
    card "Keyboard RGB"
        (case Maybe.andThen .aura maybeAsus of
            Nothing ->
                [ muted "Aura is not available" ]

            Just aura ->
                [ div [ class "big" ] [ text aura.modeLabel ]
                , div [ class "row" ]
                    [ colourSwatch aura.colour1
                    , text ("  " ++ aura.speed ++ " · " ++ aura.direction)
                    ]
                , row ("Brightness: " ++ String.fromInt aura.brightness ++ " / 3")
                , chips (List.map (.label >> chip) aura.modes)
                ]
        )


batteryCard : Maybe BatteryState -> Html Msg
batteryCard maybeBattery =
    card "Battery"
        (case maybeBattery of
            Nothing ->
                [ muted "No battery found" ]

            Just battery ->
                [ div [ class "big" ] [ text (String.fromInt battery.capacity ++ "%") ]
                , row battery.status
                , row
                    (case battery.health of
                        Just health ->
                            "Health " ++ formatPercent health

                        Nothing ->
                            "Health unknown"
                    )
                , row
                    (case battery.cycles of
                        Just cycles ->
                            String.fromInt cycles ++ " cycles"

                        Nothing ->
                            "Cycles unknown"
                    )
                ]
        )


displayCard : DisplayState -> Html Msg
displayCard state =
    card "Display"
        (case state.error of
            Just error ->
                [ muted error ]

            Nothing ->
                List.map displayOutput state.outputs
        )


displayOutput : DisplayOutput -> Html Msg
displayOutput output =
    div [ class "output" ]
        [ div [ class "row" ]
            [ strong [] [ text output.name ]
            , text ("  " ++ output.currentMode)
            ]
        , div [ class "row muted" ]
            [ text
                (String.fromInt (round (output.scale * 100))
                    ++ "% scale · rotation "
                    ++ String.fromInt output.rotation
                )
            ]
        , chips (List.map (.name >> chip) (List.take 8 output.modes))
        , if List.length output.modes > 8 then
            div [ class "muted small" ]
                [ text ("+" ++ String.fromInt (List.length output.modes - 8) ++ " more modes") ]

          else
            text ""
        ]


chargeCard : Maybe AsusState -> Html Msg
chargeCard maybeAsus =
    card "Charge"
        (case maybeAsus of
            Nothing ->
                [ muted "asusd is not available" ]

            Just asus ->
                [ row
                    ("Firmware mode: "
                        ++ Maybe.withDefault "unknown" (Maybe.map .currentLabel asus.charge)
                    )
                , row
                    ("Kernel threshold: "
                        ++ Maybe.withDefault "unknown"
                            (Maybe.map (\value -> String.fromInt value ++ "%") asus.chargeThreshold)
                    )
                , div [ class "muted small" ]
                    [ text "These are separate controls; the effective limit is verified in M3." ]
                , chips (List.map (.label >> chip) (Maybe.withDefault [] (Maybe.map .possible asus.charge)))
                ]
        )


armouryCard : String -> Maybe ArmouryAttr -> Html Msg
armouryCard title maybeAttr =
    card title
        (case maybeAttr of
            Nothing ->
                [ muted "Not available on this machine" ]

            Just attr ->
                [ div [ class "big" ] [ text attr.currentLabel ]
                , chips (List.map (.label >> chip) attr.possible)
                ]
        )


capabilityCard : Capabilities -> Html Msg
capabilityCard capabilities =
    card "Detected"
        [ div [ class "chips" ]
            [ badge "asusd" capabilities.asusd
            , badge "Aura" capabilities.aura
            , badge "KDE display" capabilities.kscreen
            , badge "power-profiles-daemon" capabilities.powerProfilesDaemon
            ]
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


chip : String -> Html msg
chip label =
    span [ class "chip" ] [ text label ]


badge : String -> Bool -> Html msg
badge label available =
    span [ class ("chip " ++ availabilityClass available) ]
        [ text (label ++ " · " ++ (if available then "available" else "missing")) ]


availabilityClass : Bool -> String
availabilityClass available =
    if available then
        "ok"

    else
        "off"


colourSwatch : List Int -> Html msg
colourSwatch rgb =
    let
        channel index =
            Maybe.withDefault 0 (List.head (List.drop index rgb))

        colour =
            "rgb("
                ++ String.fromInt (channel 0)
                ++ ", "
                ++ String.fromInt (channel 1)
                ++ ", "
                ++ String.fromInt (channel 2)
                ++ ")"
    in
    span [ class "swatch", style "background-color" colour ] []


formatPercent : Float -> String
formatPercent value =
    String.fromInt (round value) ++ "%"
