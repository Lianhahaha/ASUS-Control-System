module Page.System exposing (view)

import Format
import Html exposing (Html, div, span, text)
import Html.Attributes exposing (class)
import Model exposing (..)
import Types exposing (..)
import Ui


view : Snapshot -> Html Msg
view { system, asus, resources, capabilities } =
    div []
        [ Ui.section "Memory"
            (case resources.memory of
                Nothing ->
                    [ Ui.empty "Memory use couldn't be read." ]

                Just memory ->
                    [ usage "RAM" "" memory.usedBytes memory.totalBytes
                    , if memory.swapTotalBytes > 0 then
                        usage "Swap" "" memory.swapUsedBytes memory.swapTotalBytes

                      else
                        text ""
                    ]
            )
        , Ui.section "Storage"
            (if List.isEmpty resources.storage then
                [ Ui.empty "No mounted drives could be read." ]

             else
                List.map
                    (\volume -> usage volume.name volume.mount volume.usedBytes volume.totalBytes)
                    resources.storage
            )
        , Ui.section "About this laptop"
            [ Ui.field "Model" "" [ Ui.value (Format.product system.product) ]
            , Ui.field "System" "" [ Ui.value system.os ]
            , Ui.field "Kernel" "" [ Ui.value system.kernel ]
            , Ui.field "Desktop"
                ""
                [ Ui.value (system.desktop ++ " on " ++ Format.capitalize system.sessionType) ]
            ]
        , Ui.section "Services"
            [ service "asusd"
                "Profiles, charge limit and lighting"
                (case asus of
                    Just { daemonVersion } ->
                        Just ("Running, version " ++ daemonVersion)

                    Nothing ->
                        Nothing
                )
            , service "Aura" "Keyboard lighting control" (available capabilities.aura)
            , service "KScreen" "Display settings" (available capabilities.kscreen)
            , Ui.field "power-profiles-daemon"
                "Competes with asusd for the performance profile"
                [ Ui.value
                    (if capabilities.powerProfilesDaemon then
                        "Running"

                     else
                        "Not running"
                    )
                ]
            ]
        ]


available : Bool -> Maybe String
available isAvailable =
    if isAvailable then
        Just "Available"

    else
        Nothing


service : String -> String -> Maybe String -> Html Msg
service name role state =
    Ui.field name
        role
        [ case state of
            Just description ->
                Ui.value description

            Nothing ->
                span [ class "unavailable" ] [ text "Unavailable" ]
        ]


usage : String -> String -> Int -> Int -> Html Msg
usage name detail part whole =
    Ui.field name
        detail
        [ div [ class "usage" ]
            [ Ui.meter (Ui.percentOf part whole)
            , div [] [ text (Format.used part whole) ]
            , div [ class "field-hint" ] [ text (Format.bytes (whole - part) ++ " free") ]
            ]
        ]
