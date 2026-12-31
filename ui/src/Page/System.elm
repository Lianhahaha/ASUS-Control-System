module Page.System exposing (view)

import Format
import Html exposing (Html, button, div, span, text)
import Html.Attributes exposing (attribute, class, type_)
import Html.Events exposing (onClick)
import Model exposing (..)
import Types exposing (..)
import Ui


view : Bool -> Snapshot -> Html Msg
view appsOpen { system, hardware, asus, resources, capabilities } =
    div []
        [ Ui.section "About this laptop"
            ([ Ui.field "Model" "" [ Ui.value (Format.product system.product) ]
             , Ui.field "System" "" [ Ui.value system.os ]
             , Ui.field "Kernel" "" [ Ui.value system.kernel ]
             , Ui.field "Desktop"
                ""
                [ Ui.value (system.desktop ++ " on " ++ Format.capitalize system.sessionType) ]
             ]
                ++ optional "BIOS" hardware.bios
                ++ optional "Motherboard" hardware.board
            )
        , Ui.section "Hardware"
            (Ui.field "Processor"
                (cpuDetail hardware)
                [ Ui.value hardware.cpu ]
                :: List.indexedMap (gpu (List.length hardware.gpus)) hardware.gpus
                ++ ramRow resources
                ++ List.map disk hardware.disks
                ++ List.map adapter hardware.network
                ++ battery hardware
            )
        , Ui.section "Memory in use"
            (case resources.memory of
                Nothing ->
                    [ Ui.empty "Memory use couldn't be read." ]

                Just memory ->
                    [ usage "RAM" "" memory.usedBytes memory.totalBytes
                    , if memory.swapTotalBytes > 0 then
                        usage "Swap" "" memory.swapUsedBytes memory.swapTotalBytes

                      else
                        text ""
                    , apps appsOpen memory.totalBytes resources
                    ]
            )
        , Ui.section "Disk space"
            (if List.isEmpty resources.storage then
                [ Ui.empty "No mounted drives could be read." ]

             else
                List.map
                    (\volume -> usage volume.name volume.mount volume.usedBytes volume.totalBytes)
                    resources.storage
            )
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


{-| Where the used memory went, refreshed with everything else. The last two rows
cover what belongs to no program, so the list adds up to the RAM row above it.
-}
apps : Bool -> Int -> ResourcesState -> Html Msg
apps isOpen total { topMemory, graphicsBytes, otherBytes } =
    div [ class "disclosure-group" ]
        (button
            [ class "disclosure"
            , type_ "button"
            , attribute "aria-expanded"
                (if isOpen then
                    "true"

                 else
                    "false"
                )
            , onClick ToggleMemoryApps
            ]
            [ span [ class "chevron" ] []
            , text "What's using memory"
            ]
            :: (if not isOpen then
                    []

                else
                    List.map (appRow total) topMemory
                        ++ [ if graphicsBytes > 0 then
                                memoryRow total "Graphics" "Memory lent to the graphics chips" graphicsBytes

                             else
                                text ""
                           , memoryRow total "System and small programs" "Linux itself, and anything too small to list" otherBytes
                           ]
               )
        )


appRow : Int -> MemoryApp -> Html Msg
appRow total app =
    memoryRow total
        app.name
        ([ if app.processes > 1 then
            Just (String.fromInt app.processes ++ " processes")

           else
            Nothing
         , if app.compressedBytes >= 50 * 1024 * 1024 then
            Just (Format.bytes app.compressedBytes ++ " in compressed swap")

           else
            Nothing
         ]
            |> List.filterMap identity
            |> String.join ", "
        )
        app.bytes


memoryRow : Int -> String -> String -> Int -> Html Msg
memoryRow total name detail bytes =
    Ui.field name
        detail
        [ div [ class "usage" ]
            [ Ui.meter (Ui.percentOf bytes total)
            , div [] [ text (Format.bytes bytes) ]
            , div [ class "field-hint" ] [ text (Format.percent (Ui.percentOf bytes total) ++ " of RAM") ]
            ]
        ]


optional : String -> Maybe String -> List (Html Msg)
optional name reading =
    case reading of
        Just text ->
            [ Ui.field name "" [ Ui.value text ] ]

        Nothing ->
            []


cpuDetail : Hardware -> String
cpuDetail hardware =
    String.fromInt hardware.cores
        ++ " cores, "
        ++ String.fromInt hardware.threads
        ++ " threads"
        ++ (case hardware.maxMhz of
                Just mhz ->
                    ", up to " ++ Format.gigahertz mhz

                Nothing ->
                    ""
           )


{-| Laptops like this one have two graphics chips, so they are numbered.
-}
gpu : Int -> Int -> String -> Html Msg
gpu count index name =
    Ui.field
        (if index == 0 || count < 2 then
            "Graphics"

         else
            "Graphics " ++ String.fromInt (index + 1)
        )
        ""
        [ Ui.value name ]


ramRow : ResourcesState -> List (Html Msg)
ramRow resources =
    case resources.memory of
        Just { totalBytes } ->
            [ Ui.field "Memory" "" [ Ui.value (Format.ramSize totalBytes) ] ]

        Nothing ->
            []


disk : Disk -> Html Msg
disk drive =
    Ui.field "Drive" (Format.diskSize drive.sizeBytes) [ Ui.value drive.model ]


adapter : String -> Html Msg
adapter name =
    let
        lower =
            String.toLower name
    in
    Ui.field
        (if String.contains "wireless" lower || String.contains "802.11" lower || String.contains "wi-fi" lower then
            "Wi-Fi"

         else
            "Ethernet"
        )
        ""
        [ Ui.value name ]


battery : Hardware -> List (Html Msg)
battery hardware =
    case hardware.batteryModel of
        Just model ->
            [ Ui.field "Battery"
                (case hardware.batteryDesignWh of
                    Just wh ->
                        String.fromFloat (toFloat (round (wh * 10)) / 10) ++ " Wh when new"

                    Nothing ->
                        ""
                )
                [ Ui.value model ]
            ]

        Nothing ->
            []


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
