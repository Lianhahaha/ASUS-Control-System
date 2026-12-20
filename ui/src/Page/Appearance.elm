module Page.Appearance exposing (view)

import Html exposing (Html, button, div, img, span, text)
import Html.Attributes as A exposing (alt, attribute, class, src)
import Html.Events exposing (onClick)
import Html.Lazy exposing (lazy, lazy2)
import Model exposing (..)
import Types exposing (..)
import Ui


view : Model -> Snapshot -> Html Msg
view model snapshot =
    let
        appearance =
            snapshot.appearance
    in
    div []
        [ case appearance.error of
            Just message ->
                Ui.empty message

            Nothing ->
                text ""
        , lazy2 wallpaper model.wallpaperTarget appearance
        , lazy liveWallpapers appearance
        , lazy2 stills model.wallpaperTarget appearance
        ]


wallpaper : WallpaperTarget -> AppearanceState -> Html Msg
wallpaper target appearance =
    Ui.section "Wallpaper"
        [ div [ class "surfaces" ]
            [ case playing appearance of
                Just video ->
                    surface target DesktopWallpaper "Desktop" "Live" video.previewUrl

                Nothing ->
                    surface target DesktopWallpaper "Desktop" "" appearance.currentWallpaperUrl
            , surface target
                LockWallpaper
                "Lock screen"
                (if appearance.lockWallpaperUrl == Nothing then
                    "Same as desktop"

                 else
                    ""
                )
                (if appearance.lockWallpaperUrl == Nothing then
                    appearance.currentWallpaperUrl

                 else
                    appearance.lockWallpaperUrl
                )
            ]
        ]


{-| Pictures for the desktop or the lock screen, whichever is selected above.
-}
stills : WallpaperTarget -> AppearanceState -> Html Msg
stills target appearance =
    let
        shown =
            24

        current =
            case target of
                DesktopWallpaper ->
                    appearance.currentWallpaper

                LockWallpaper ->
                    appearance.lockWallpaper
    in
    Ui.section "Pictures"
        [ div [ class "library-bar" ]
            [ button [ class "button", onClick (PickWallpaper target) ] [ text "Choose a file…" ]
            , case ( target, appearance.currentWallpaper ) of
                ( LockWallpaper, Just path ) ->
                    button [ class "button quiet", onClick (SetLockWallpaper path) ] [ text "Match the desktop" ]

                _ ->
                    text ""
            , span [ class "library-count" ]
                [ text
                    (if List.length appearance.wallpapers > shown then
                        "Showing " ++ String.fromInt shown ++ " of " ++ String.fromInt (List.length appearance.wallpapers) ++ " installed"

                     else
                        String.fromInt (List.length appearance.wallpapers) ++ " installed"
                    )
                ]
            ]
        , div [ class "library" ] (List.map (tile target current) (List.take shown appearance.wallpapers))
        ]


{-| The video the desktop is playing, if the live wallpaper is on.
-}
playing : AppearanceState -> Maybe LiveWallpaper
playing appearance =
    appearance.currentLiveWallpaper
        |> Maybe.andThen
            (\path -> List.head (List.filter (\video -> video.path == path) appearance.liveWallpapers))


liveWallpapers : AppearanceState -> Html Msg
liveWallpapers appearance =
    Ui.section "Live wallpapers"
        [ div [ class "library-bar" ]
            [ button [ class "button", onClick PickLiveWallpaper ] [ text "Add a video…" ]
            , case appearance.currentLiveWallpaper of
                Just _ ->
                    button [ class "button quiet", onClick StopLiveWallpaper ] [ text "Use a still wallpaper" ]

                Nothing ->
                    text ""
            , span [ class "library-count" ]
                [ text
                    (case List.length appearance.liveWallpapers of
                        1 ->
                            "1 video"

                        count ->
                            String.fromInt count ++ " videos"
                    )
                ]
            ]
        , div [ class "field-hint live-note" ]
            [ text "A video plays on the desktop only, without sound. It keeps the graphics chip busy, so it uses more battery." ]
        , if List.isEmpty appearance.liveWallpapers then
            Ui.empty "No videos yet. Add an mp4, webm, mkv, mov or m4v file."

          else
            div [ class "library" ]
                (List.map (liveTile appearance.currentLiveWallpaper) appearance.liveWallpapers)
        ]


liveTile : Maybe String -> LiveWallpaper -> Html Msg
liveTile current video =
    button
        [ class "tile"
        , A.type_ "button"
        , A.title video.name
        , attribute "aria-pressed"
            (if Just video.path == current then
                "true"

             else
                "false"
            )
        , onClick (SetLiveWallpaper video.path)
        ]
        [ case video.previewUrl of
            Just url ->
                img [ src url, alt "", attribute "loading" "lazy" ] []

            Nothing ->
                div [ class "tile-none" ] []
        , span [] [ text video.name ]
        , span [ class "tile-detail" ] [ text (detail video) ]
        ]


detail : LiveWallpaper -> String
detail video =
    String.fromInt video.width
        ++ "×"
        ++ String.fromInt video.height
        ++ (if video.seconds > 0 then
                " · " ++ String.fromInt (round video.seconds) ++ " s"

            else
                ""
           )


{-| Desktop and lock screen share one library; the selected surface is the one
a tile applies to.
-}
surface : WallpaperTarget -> WallpaperTarget -> String -> String -> Maybe String -> Html Msg
surface selected target name note maybeUrl =
    button
        [ class "surface"
        , A.type_ "button"
        , attribute "aria-pressed"
            (if selected == target then
                "true"

             else
                "false"
            )
        , onClick (ChooseWallpaperTarget target)
        ]
        [ case maybeUrl of
            Just url ->
                img [ src url, alt "" ] []

            Nothing ->
                div [ class "surface-none" ] [ text "No wallpaper set" ]
        , div [ class "surface-name" ] [ span [] [ text name ], span [ class "field-hint" ] [ text note ] ]
        ]


tile : WallpaperTarget -> Maybe String -> WallpaperItem -> Html Msg
tile target current item =
    button
        [ class "tile"
        , A.type_ "button"
        , A.title item.name
        , attribute "aria-pressed"
            (if Just item.path == current then
                "true"

             else
                "false"
            )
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
                img [ src url, alt "", attribute "loading" "lazy" ] []

            Nothing ->
                div [ class "tile-none" ] []
        , span [] [ text item.name ]
        ]
