def canon:
  if type != "string" then ""
  else
    ascii_downcase as $raw
    | (
        if ($raw | test("^[a-z]{3}-")) then $raw[0:3]
        elif ($raw | test("^[a-z]{2}-")) then $raw[0:2]
        else $raw
        end
      ) as $l
    | {
        "": "",
        "und": "",
        "undetermined": "",
        "unknown": "",
        "mul": "",
        "zxx": "",
        "en": "eng",
        "eng": "eng",
        "ja": "jpn",
        "jp": "jpn",
        "jpn": "jpn",
        "ko": "kor",
        "kor": "kor",
        "zh": "zho",
        "zho": "zho",
        "chi": "zho",
        "fr": "fra",
        "fra": "fra",
        "fre": "fra",
        "de": "deu",
        "deu": "deu",
        "ger": "deu",
        "es": "spa",
        "spa": "spa",
        "pt": "por",
        "por": "por",
        "it": "ita",
        "ita": "ita",
        "ru": "rus",
        "rus": "rus",
        "nl": "nld",
        "nld": "nld",
        "dut": "nld",
        "sv": "swe",
        "swe": "swe",
        "no": "nor",
        "nor": "nor",
        "da": "dan",
        "dan": "dan",
        "fi": "fin",
        "fin": "fin",
        "pl": "pol",
        "pol": "pol",
        "cs": "ces",
        "ces": "ces",
        "cze": "ces",
        "ar": "ara",
        "ara": "ara",
        "hi": "hin",
        "hin": "hin",
        "th": "tha",
        "tha": "tha",
        "vi": "vie",
        "vie": "vie",
        "tr": "tur",
        "tur": "tur",
        "he": "heb",
        "heb": "heb",
        "id": "ind",
        "ind": "ind",
        "uk": "ukr",
        "ukr": "ukr"
      } as $map
    | if $map[$l] != null then $map[$l] else $l end
  end;

def num($v):
  if $v == null then empty
  elif ($v | type) == "number" then $v
  elif ($v | type) == "string" and ($v | test("^[0-9]+$")) then ($v | tonumber)
  else empty
  end;

def channels:
  if (.channels | type) == "number" then .channels
  elif ((.ch_layout.nb_channels // null) | type) == "number" then .ch_layout.nb_channels
  else
    ((.channel_layout // "") | ascii_downcase) as $c
    | if $c == "mono" then 1
      elif $c == "stereo" then 2
      elif $c == "2.1" then 3
      elif ($c | test("^5\\.1")) then 6
      elif ($c | test("^6\\.1")) then 7
      elif ($c | test("^7\\.1")) then 8
      else 0
      end
  end;

def bitrate:
  [num(.bit_rate), num(.tags.BPS // null), num(.tags["BPS-eng"] // null)]
  | if length == 0 then 0 else max end;

def flag($k):
  (.disposition[$k] // 0) == 1;

def title:
  .tags.title // "";

def is_commentary:
  flag("comment") or ((title | ascii_downcase) | test("commentary"));

def is_vi:
  flag("visual_impaired");

def text_codec:
  .codec_name as $c
  | ["subrip","srt","ass","ssa","webvtt","mov_text","text","subviewer","subviewer1","microdvd","sami","stl","realtext","jacsub","vplayer","hdmv_text_subtitle","ttml","dvb_teletext"]
  | index($c) != null;

def image_codec:
  .codec_name as $c
  | ["hdmv_pgs_subtitle","pgssub","dvd_subtitle","vobsub","dvb_subtitle","xsub","pgs"]
  | index($c) != null;

def disp_join($default; $forced; $hi; $comment):
  [
    (if $default then "default" else empty end),
    (if $forced then "forced" else empty end),
    (if $hi then "hearing_impaired" else empty end),
    (if $comment then "comment" else empty end)
  ]
  | if length == 0 then "0" else join("+") end;

def better($a; $b):
  if (($a.channels > 2) and ($b.channels <= 2)) then true
  elif (($b.channels > 2) and ($a.channels <= 2)) then false
  elif ($a.default and ($b.default | not)) then true
  elif ($b.default and ($a.default | not)) then false
  elif ($a.channels != $b.channels) then ($a.channels > $b.channels)
  else ($a.index < $b.index)
  end;

def pick($group):
  if ($group | length) == 0 then null
  else
    reduce $group[] as $x (null; if . == null or better($x; .) then $x else . end)
  end;

def in_list($x; $xs):
  ($xs | index($x)) != null;

def lang_allowed($a; $has_eng; $keep_langs; $eng_max_ch):
  if $has_eng then
    in_list($a.language; $keep_langs)
    or (
      $a.language == ""
      and ($a.commentary | not)
      and ($a.vi | not)
      and ($a.channels > $eng_max_ch)
    )
  else
    true
  end;

def tag_lang($language):
  if $language == "" then "und" else $language end;

($keep // []) as $keep_in
| ($image_subs // "auto") as $image_subs
| ($audio_mode // "library") as $audio_mode
| (
    ["eng"]
    + (
      $keep_in
      | map(gsub("^\\s+|\\s+$"; "") | canon)
      | map(select(. != ""))
    )
    | reduce .[] as $x ([]; if in_list($x; .) then . else . + [$x] end)
  ) as $keep_langs
| (
    [
      .streams[]?
      | select(.codec_type == "audio")
      | {
          index,
          codec: .codec_name,
          channels: channels,
          bitrate: bitrate,
          language: ((.tags.language // "") | canon),
          title: title,
          commentary: is_commentary,
          vi: is_vi,
          default: flag("default")
        }
    ]
  ) as $audios
| (
    [
      .streams[]?
      | select(.codec_type == "video" and ((.disposition.attached_pic // 0) != 1))
    ][0]
  ) as $video
| if $video == null then
    {error: "no video stream"}
  else
    (
      [$audios[] | select(.language == "eng" and (.commentary | not) and (.vi | not))]
    ) as $eng_main
    | ($eng_main | length > 0) as $has_eng
    | ($eng_main | map(.channels) | if length == 0 then 0 else max end) as $eng_max_ch
    | ([$audios[] | select(lang_allowed(.; $has_eng; $keep_langs; $eng_max_ch) and (.vi | not))]) as $no_vi
    | (
        if ($no_vi | length) > 0 then $no_vi
        else [$audios[] | select(lang_allowed(.; $has_eng; $keep_langs; $eng_max_ch))]
        end
      ) as $allowed
    | (if ($allowed | length) > 0 then $allowed else $audios end) as $pool
    | ([$pool[] | select(.commentary | not)]) as $noncomm
    | (if ($noncomm | length) > 0 then $noncomm else $pool end) as $primary_pool
    | (
        reduce ($keep_langs + [""] + ($primary_pool | map(.language)))[] as $l
          ([];
            if (($primary_pool | map(.language) | index($l)) == null) then .
            elif in_list($l; .) then .
            else . + [$l]
            end
          )
      ) as $lang_order
    | (
        [
          $lang_order[] as $l
          | ($primary_pool | map(select(.language == $l))) as $g
          | pick($g)
          | select(. != null)
        ]
      ) as $primaries
    | (
        if ($primary_pool | any(.language == "eng")) then "eng"
        elif ([$primary_pool[] | select(.default)] | length) > 0 then
          ([$primary_pool[] | select(.default)][0].language)
        elif ($primaries | length) > 0 then $primaries[0].language
        elif ($audios | length) > 0 then $audios[0].language
        else ""
        end
      ) as $preferred
    | (
        def qualifies($a):
          $a.codec == "aac"
          and $a.channels == 2
          and ($a.commentary | not)
          and ($a.vi | not)
          and ($a.language == $preferred)
          and ($a.bitrate == 0 or ($a.bitrate >= 160000 and $a.bitrate <= 224000));
        [$primary_pool[] | select(qualifies(.))]
        | sort_by([
            (if .default then 0 else 1 end),
            (if .bitrate == 0 then 0 else ((.bitrate - 192000) | fabs) end),
            .index
          ])
      ) as $aac_cands
    | (
        def source_group:
          ([$primary_pool[] | select(.language == $preferred and (.commentary | not))]) as $g
          | if ($g | length) > 0 then $g
            else
              ([$primary_pool[] | select(.language == $preferred)]) as $g2
              | if ($g2 | length) > 0 then $g2
                elif ($primary_pool | length) > 0 then $primary_pool
                else $audios
                end
            end;
        if ($audios | length) == 0 then null
        elif ($aac_cands | length) > 0 then
          ($aac_cands[0]) as $a
          | {
              index: $a.index,
              action: "copy",
              role: "stereo",
              language: tag_lang($a.language),
              channels: 2,
              codec: "aac",
              title: null,
              disposition: "0"
            }
        else
          (source_group | sort_by([-.channels, (if .default then 0 else 1 end), .index])[0]) as $src
          | {
              index: $src.index,
              action: "aac",
              role: "stereo",
              language: tag_lang(if $preferred == "" then $src.language else $preferred end),
              channels: 2,
              codec: "aac",
              title: "AAC Stereo",
              disposition: "0"
            }
        end
      ) as $stereo
    | (
        if $audio_mode == "stereo" then
          if $stereo == null then [] else [$stereo + {disposition: "default"}] end
        else
          (
            [
              $primaries[]
              | select(
                  $stereo == null
                  or .index != $stereo.index
                  or $stereo.action != "copy"
                )
              | {
                  index,
                  action: "copy",
                  role: (if .channels > 2 then "surround" else "primary" end),
                  language: tag_lang(.language),
                  channels,
                  codec,
                  title: null,
                  commentary,
                  disposition: "0"
                }
            ]
            + (if $stereo == null then [] else [$stereo] end)
            + [
                $pool[]
                | select(.commentary)
                | select(
                    . as $c
                    | ([$primaries[] | select(.index == $c.index)] | length) == 0
                  )
                | {
                    index,
                    action: "copy",
                    role: "commentary",
                    language: tag_lang(.language),
                    channels,
                    codec,
                    title: null,
                    commentary: true,
                    disposition: "comment"
                  }
              ]
          )
        end
      ) as $audio_items_raw
    | (
        if ($audio_items_raw | map(select(.role == "surround")) | length) > 0 then
          ($audio_items_raw | map(select(.role == "surround"))[0].index) as $def
          | [
              $audio_items_raw[]
              | if .index == $def and .role == "surround" then
                  .disposition = "default"
                else
                  .
                end
            ]
        elif ($audio_items_raw | map(select(.role == "primary")) | length) > 0 then
          ($audio_items_raw | map(select(.role == "primary"))[0].index) as $def
          | [
              $audio_items_raw[]
              | if .index == $def and .role == "primary" then
                  .disposition = "default"
                else
                  .
                end
            ]
        elif ($audio_items_raw | length) > 0 then
          [
            $audio_items_raw[0] + {disposition: "default"}
          ]
          + $audio_items_raw[1:]
        else
          []
        end
      ) as $audio_items
    | (
        [
          .streams[]?
          | select(.codec_type == "subtitle")
          | {
              index,
              codec: .codec_name,
              language: ((.tags.language // "") | canon),
              title: title,
              forced: flag("forced"),
              default: flag("default"),
              hearing_impaired: flag("hearing_impaired"),
              commentary: is_commentary,
              kind: (if image_codec then "image" elif text_codec then "text" else "text" end)
            }
          | .role = (
              if .forced then "forced"
              elif .hearing_impaired then "sdh"
              elif .commentary then "commentary"
              else "full"
              end
            )
        ]
      ) as $subs
    | ($subs | any(.language == "eng")) as $has_eng_sub
    | (
        [
          $subs[]
          | select(
              .language == "eng"
              or (.language == "" and .forced)
              or (($has_eng_sub | not) and .language == "")
            )
        ]
      ) as $sub_lang
    | (
        ["full","forced","sdh","commentary"] as $roles
        | [
            $roles[] as $role
            | ([$sub_lang[] | select(.role == $role)]) as $group
            | if ($group | length) == 0 then empty
              else
                ([$group[] | select(.kind == "text")]) as $texts
                | ([$group[] | select(.kind == "image")]) as $images
                | if $image_subs == "drop" then $texts[]
                  elif $image_subs == "keep" then $group[]
                  elif ($texts | length) > 0 then $texts[]
                  else $images[]
                  end
              end
          ]
      ) as $kept_subs
    | ($sub_lang | any(.default)) as $wanted_default
    | (
        [
          $kept_subs[]
          | if .kind == "image" then .default = false else . end
        ]
      ) as $cleared
    | (
        if ([$cleared[] | select(.default)] | length) > 0 then $cleared
        elif $wanted_default then
          (
            ([$cleared[] | select(.kind == "text" and .role == "full")][0].index) as $full
            | ([$cleared[] | select(.kind == "text")][0].index) as $any_text
            | (if $full != null then $full elif $any_text != null then $any_text else null end) as $pick
            | if $pick == null then $cleared
              else [$cleared[] | if .index == $pick then .default = true else . end]
              end
          )
        else $cleared
        end
      ) as $final_subs
    | (
        ($audio_items | map(select(.action == "copy") | .index)) as $copied
        | ($audio_items | map(select(.action == "aac") | .index)) as $aac_src
        | [
            $audios[]
            | select(in_list(.index; $copied) | not)
            | {
                index,
                language: tag_lang(.language),
                codec,
                reason: (
                  if in_list(.index; $aac_src) then "transcoded to AAC stereo"
                  elif .vi then "visual impaired"
                  elif ($has_eng and (lang_allowed(.; $has_eng; $keep_langs; $eng_max_ch) | not)) then "unused dub"
                  else "duplicate"
                  end
                )
              }
          ]
      ) as $dropped_audio
    | (
        ($final_subs | map(.index)) as $kept_idx
        | [
            $subs[]
            | select(in_list(.index; $kept_idx) | not)
            | {
                index,
                language: tag_lang(.language),
                codec,
                reason: (
                  if (.language != "eng" and .language != "") then "other language"
                  elif .kind == "image" and $image_subs == "drop" then "image subtitles dropped"
                  elif .kind == "image" then "image subtitles dropped in favor of text"
                  else "duplicate"
                  end
                )
              }
          ]
      ) as $dropped_subtitles
    | (
        [
          (if $has_eng or ($audios | length) == 0 then empty else "no English audio; keeping the original audio so the file is not silent" end),
          (
            if ([$final_subs[] | select(.kind == "image")] | length) > 0
              and ([$final_subs[] | select(.kind == "text")] | length) == 0
            then "keeping image subtitles because no text subtitles are present; Plex burns image subtitles in. Pass --image-subs drop to remove them."
            elif $image_subs == "drop"
              and ([$sub_lang[] | select(.kind == "image")] | length) > 0
              and ([$final_subs[] | select(.kind == "text")] | length) == 0
            then "dropped image subtitles and no text subtitles remain"
            else empty
            end
          )
        ]
      ) as $warnings
    | {
        video: {
          index: $video.index,
          codec: $video.codec_name,
          width: $video.width,
          height: $video.height,
          pix_fmt: ($video.pix_fmt // ""),
          profile: ($video.profile // ""),
          color_primaries: ($video.color_primaries // ""),
          color_transfer: ($video.color_transfer // ""),
          color_space: ($video.color_space // "")
        },
        audio: [
          $audio_items[]
          | {
              index,
              action,
              role,
              language,
              channels,
              codec,
              title,
              disposition
            }
        ],
        subtitles: [
          $final_subs[]
          | {
              index,
              codec,
              out_codec: (if .codec == "mov_text" or .codec == "text" then "srt" else "copy" end),
              language: tag_lang(.language),
              role,
              kind,
              default,
              forced,
              hearing_impaired,
              title: (if .title == "" then null else .title end),
              disposition: disp_join(.default; .forced; .hearing_impaired; .commentary)
            }
        ],
        attachments: [
          .streams[]?
          | select(.codec_type == "attachment")
          | .index
        ],
        dropped_audio: $dropped_audio,
        dropped_subtitles: $dropped_subtitles,
        warnings: $warnings
      }
  end
