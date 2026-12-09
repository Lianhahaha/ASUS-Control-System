module Main exposing (main)

import Api
import Browser
import Decode
import Html exposing (..)
import Html.Attributes exposing (class, style, type_, value)
import Html.Events exposing (on, onClick)
import Json.Decode as Json
import Types exposing (..)


type alias Model =
    { state : LoadState
    , busy : Bool
    , error : Maybe String
    }


type LoadState
    = Loading
    | Ready Snapshot
    | Failed String


type Msg
    = GotMessage Json.Value
    | Reload
    | SetAura AuraRequest


init : () -> ( Model, Cmd Msg )
init _ =
    ( { state = Loading, busy = True, error = Nothing }, Api.requestSnapshot )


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

                _ ->
                    ( { model
                        | state = Failed "Unknown message from the Tauri bridge"
                        , busy = False
                      }
                    , Cmd.none
                    )

        Reload ->
            ( { model | state = Loading, busy = True, error = Nothing }, Api.requestSnapshot )

        SetAura request ->
            ( { model | busy = True, error = Nothing }, Api.setAura request )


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
        [ viewHeader model.busy
        , case model.state of
            Loading ->
                viewLoading

            Failed message ->
                viewError message

            Ready snapshot ->
                div []
                    [ viewErrorBanner model.error
                    , viewDashboard snapshot
                    ]
        ]


viewHeader : Bool -> Html Msg
viewHeader busy =
    header [ class "top" ]
        [ div []
            [ h1 [] [ text "ASUS Control System" ]
            , p [ class "subtitle" ]
                [ text "A centralized control center for ASUS laptops on Arch Linux" ]
            ]
        , div [ class "actions" ]
            [ if busy then
                span [ class "busy" ] [ text "Applying…" ]

              else
                text ""
            , button [ class "button", onClick Reload ] [ text "Refresh" ]
            ]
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
                let
                    base =
                        auraRequest aura
                in
                [ div [ class "big" ] [ text aura.modeLabel ]
                , div [ class "row" ]
                    [ colourSwatch aura.colour1
                    , text ("  " ++ aura.speed ++ " · " ++ aura.direction)
                    ]
                , div [ class "row label" ] [ text "Effect" ]
                , chips (List.map (auraModeButton base aura.mode) aura.modes)
                , div [ class "row label" ] [ text "Speed" ]
                , chips (List.map (speedButton base aura.speed) [ "Low", "Med", "High" ])
                , div [ class "row label" ] [ text "Direction" ]
                , chips (List.map (directionButton base aura.direction) [ "Left", "Right" ])
                , div [ class "row label" ] [ text "Colours" ]
                , div [ class "row" ]
                    [ colorInput (hexOf aura.colour1) (\hex -> { base | colour1 = hexToRgb hex })
                    , colorInput (hexOf aura.colour2) (\hex -> { base | colour2 = hexToRgb hex })
                    , text " primary / secondary"
                    ]
                , div [ class "row label" ] [ text "Brightness" ]
                , chips (List.map (brightnessButton base aura.brightness) (List.range 0 3))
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
                            (Maybe.map (\val -> String.fromInt val ++ "%") asus.chargeThreshold)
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


colorInput : String -> (String -> AuraRequest) -> Html Msg
colorInput current makeRequest =
    input
        [ type_ "color"
        , value current
        , class "color-input"
        , on "change" (Json.map (SetAura << makeRequest) Json.string)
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
