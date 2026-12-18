#!/usr/bin/env bash
# Standardize Plex media and, when a mode asks for it, encode HEVC Main 10
# with AMD VAAPI (hevc_vaapi on /dev/dri/renderD128).
# Needs ffmpeg, ffprobe, and jq on PATH. The Nix package pins those.

set -o errexit
set -o nounset
set -o pipefail

dry_run=0
force=0
image_subs=auto
qp=
keep_langs=()
keep_json='[]'
dir_1080=${PLEX_MEDIA_1080P_DIR:-/mnt/snowy/media/Movies-1080p}
movies_root=${PLEX_MEDIA_MOVIES_ROOT:-/mnt/snowy/media/Movies}
vaapi_device=${PLEX_MEDIA_VAAPI_DEVICE:-/dev/dri/renderD128}
mode=
positional=()
inputs=()
MEDIA=()
ok_count=0
skip_count=0
fail_count=0
tmp_file=
PROBE=
PLAN=
FF_CMD=()
JOB_INPUT=
JOB_DEST=
JOB_ACTION=
JOB_QP=
JOB_DOWNSCALE=0
JOB_AUDIO_MODE=
JOB_REPLACE=0

log() {
  printf '%s\n' "$*" >&2
}

die() {
  log "error: $*"
  exit 2
}

usage() {
  cat <<'EOF'
Usage: plex-media [options] <4k|1080p|tv> <path>...

Standardize Plex movies and episodes with ffmpeg. Video encodes use AMD VAAPI
(hevc_vaapi, HEVC Main 10) on the device below.

Modes:
  4k      Remux the original to MKV without re-encoding video. Keep the primary
          surround track, ensure English AAC stereo at 192k, and clean languages
          and subtitles. Also write a separate 1080p HEVC Main 10 copy (QP 20,
          VAAPI scale to 1080p, English AAC stereo) under the 1080p library.
  1080p   HEVC Main 10 in MKV (QP 20) with English AAC stereo at 192k, keeping
          primary surround when the file has it. If the video is already HEVC
          and --force is not set, video is copied and only audio and subtitles
          are cleaned.
  tv      Same as 1080p with QP 23.

Audio keeps English, plus languages passed to --keep-lang. If a file has no
English audio, the original audio is kept so foreign films and anime stay
audible. Other dubs are dropped. One AAC stereo 192k track is always ensured
when the file has audio.

Subtitles keep English and English forced. Other languages are dropped. When
both text (SRT/ASS) and image (PGS/VobSub) subtitles exist for the same role,
text is kept so Plex does not burn in image subtitles.

Paths may be files or directories. Directories are searched recursively.
A temp file is written beside the destination and replaces it only after
ffmpeg succeeds and the output is non-empty and readable.

Options:
  -n, --dry-run              Print the plan and ffmpeg command; write nothing
  -f, --force                Re-encode video even when it is already HEVC, and
                             overwrite an existing 1080p copy or sibling MKV
      --keep-lang LANG       Extra audio language to keep (repeatable, or
                             comma-separated). en/eng and ja/jpn are accepted
      --image-subs MODE      auto (default), keep, or drop
      --1080p-dir DIR        Where 4k mode writes 1080p copies
                             (env PLEX_MEDIA_1080P_DIR)
      --movies-root DIR      Library root used to preserve subfolders
                             (env PLEX_MEDIA_MOVIES_ROOT)
      --vaapi-device PATH    VAAPI render node (env PLEX_MEDIA_VAAPI_DEVICE)
      --qp N                 Override the encode QP (0-51)
  -h, --help                 Show this help

Defaults:
  VAAPI device   /dev/dri/renderD128
  1080p library  /mnt/snowy/media/Movies-1080p
  movies root    /mnt/snowy/media/Movies

Examples:
  plex-media 4k "/mnt/snowy/media/Movies/Foo (2020)/Foo (2020) 2160p.mkv"
  plex-media --keep-lang jpn --dry-run 1080p episode.mkv
  plex-media --image-subs drop tv /mnt/snowy/media/TV/Show
EOF
}

resolve_plan_jq() {
  if [[ -z ${PLAN_JQ:-} ]]; then
    PLAN_JQ="$(dirname "${BASH_SOURCE[0]}")/plex-media.jq"
  fi
  [[ -f $PLAN_JQ ]] || die "missing stream plan: ${PLAN_JQ}"
}

qp_for_mode() {
  if [[ -n $qp ]]; then
    printf '%s' "$qp"
    return
  fi
  case $1 in
    tv) printf '23' ;;
    *) printf '20' ;;
  esac
}

resolution_name() {
  local stem=$1
  local updated
  updated=$(
    printf '%s' "$stem" | sed -E \
      -e 's/2160[Pp]/{1080p}/g' \
      -e 's/(^|[^[:alnum:]])[Uu][Hh][Dd]([^[:alnum:]]|$)/\1{1080p}\2/g' \
      -e 's/(^|[^[:alnum:]])4[Kk]([^[:alnum:]]|$)/\1{1080p}\2/g' \
      -e 's/(\{1080p\})([^[:alnum:]]+\{1080p\})+/{1080p}/g' \
      -e 's/\{1080p\}/1080p/g'
  )
  if [[ $updated == "$stem" ]]; then
    if [[ $stem =~ 1080[Pp] ]]; then
      printf '%s' "$stem"
    else
      printf '%s - 1080p' "$stem"
    fi
  else
    printf '%s' "$updated"
  fi
}

in_place_dest() {
  local input dir base stem
  input=$(realpath -m -- "$1")
  dir=$(dirname -- "$input")
  base=$(basename -- "$input")
  stem=${base%.*}
  printf '%s/%s.mkv' "$dir" "$stem"
}

derivative_dest() {
  local input root dest_root parent rel stem newstem
  input=$(realpath -m -- "$1")
  root=$(realpath -m -- "$movies_root")
  dest_root=$(realpath -m -- "$dir_1080")
  parent=$(dirname -- "$input")
  stem=$(basename -- "$input")
  stem=${stem%.*}
  newstem=$(resolution_name "$stem")
  case $parent in
    "$root" | "$root"/*)
      rel=${parent#"$root"}
      rel=${rel#/}
      if [[ -n $rel ]]; then
        printf '%s/%s/%s.mkv' "$dest_root" "$rel" "$newstem"
      else
        printf '%s/%s.mkv' "$dest_root" "$newstem"
      fi
      ;;
    *)
      printf '%s/%s.mkv' "$dest_root" "$newstem"
      ;;
  esac
}

is_media() {
  local ext=${1##*.}
  ext=${ext,,}
  case $ext in
    mkv | mp4 | m4v | avi | mov | wmv | ts | m2ts | mts | webm | mpg | mpeg | vob | m2v) return 0 ;;
    *) return 1 ;;
  esac
}

video_geometry() {
  ffprobe -v error -show_streams -print_format json -- "$1" | jq -er '
    [ .streams[]
      | select(.codec_type == "video" and ((.disposition.attached_pic // 0) != 1))
    ][0]
    | if . == null or .width == null or .height == null then empty
      else "\(.width)x\(.height)"
      end
  '
}

plan_streams() {
  local audio_mode=$1
  jq -c \
    --argjson keep "$keep_json" \
    --arg image_subs "$image_subs" \
    --arg audio_mode "$audio_mode" \
    -f "$PLAN_JQ"
}

print_cmd() {
  local arg line=""
  for arg in "$@"; do
    line+=" $(printf '%q' "$arg")"
  done
  printf '%s\n' "${line# }"
}

add_color() {
  local flag=$1 value=$2
  case $value in
    "" | unknown | null | reserved | unspecified) ;;
    *) FF_CMD+=("$flag" "$value") ;;
  esac
}

build_cmd() {
  local decode_mode=$1
  local video_index row idx i action_a lang title disp out_codec
  video_index=$(jq -r '.video.index' <<<"$PLAN")
  FF_CMD=(ffmpeg -nostdin -hide_banner)
  if [[ $decode_mode == hw ]]; then
    FF_CMD+=(
      -hwaccel vaapi
      -hwaccel_device "$vaapi_device"
      -hwaccel_output_format vaapi
      -extra_hw_frames 24
    )
  elif [[ $decode_mode == sw ]]; then
    FF_CMD+=(
      -init_hw_device "vaapi=va:${vaapi_device}"
      -filter_hw_device va
    )
  fi
  FF_CMD+=(-i "$JOB_INPUT" -map "0:${video_index}")

  while IFS= read -r row; do
    [[ -n $row ]] || continue
    idx=$(jq -r '.index' <<<"$row")
    FF_CMD+=(-map "0:${idx}")
  done < <(jq -c '.audio[]?' <<<"$PLAN")

  while IFS= read -r row; do
    [[ -n $row ]] || continue
    idx=$(jq -r '.index' <<<"$row")
    FF_CMD+=(-map "0:${idx}")
  done < <(jq -c '.subtitles[]?' <<<"$PLAN")

  while IFS= read -r idx; do
    [[ -n $idx ]] || continue
    FF_CMD+=(-map "0:${idx}")
  done < <(jq -r '.attachments[]?' <<<"$PLAN")

  FF_CMD+=(-map_chapters 0 -c copy -max_muxing_queue_size 2048)

  if [[ $JOB_ACTION == encode ]]; then
    local vf
    if [[ $decode_mode == hw ]]; then
      if [[ $JOB_DOWNSCALE -eq 1 ]]; then
        vf='scale_vaapi=w=1920:h=1080:force_original_aspect_ratio=decrease:force_divisible_by=2:format=p010'
      else
        vf='scale_vaapi=format=p010'
      fi
    elif [[ $JOB_DOWNSCALE -eq 1 ]]; then
      vf='format=p010le,hwupload,scale_vaapi=w=1920:h=1080:force_original_aspect_ratio=decrease:force_divisible_by=2:format=p010'
    else
      vf='format=p010le,hwupload,scale_vaapi=format=p010'
    fi
    FF_CMD+=(
      -vf "$vf"
      -c:v hevc_vaapi
      -profile:v main10
      -rc_mode:v CQP
      -qp:v "$JOB_QP"
    )
    add_color -color_primaries "$(jq -r '.video.color_primaries // empty' <<<"$PLAN")"
    add_color -color_trc "$(jq -r '.video.color_transfer // empty' <<<"$PLAN")"
    add_color -colorspace "$(jq -r '.video.color_space // empty' <<<"$PLAN")"
  fi

  i=0
  while IFS= read -r row; do
    [[ -n $row ]] || continue
    action_a=$(jq -r '.action' <<<"$row")
    lang=$(jq -r '.language' <<<"$row")
    title=$(jq -r '.title // empty' <<<"$row")
    disp=$(jq -r '.disposition' <<<"$row")
    if [[ $action_a == aac ]]; then
      FF_CMD+=(-c:a:"$i" aac -b:a:"$i" 192k -ac:a:"$i" 2)
    fi
    FF_CMD+=(-metadata:s:a:"$i" "language=${lang}" -disposition:a:"$i" "$disp")
    if [[ -n $title ]]; then
      FF_CMD+=(-metadata:s:a:"$i" "title=${title}")
    fi
    i=$((i + 1))
  done < <(jq -c '.audio[]?' <<<"$PLAN")

  i=0
  while IFS= read -r row; do
    [[ -n $row ]] || continue
    out_codec=$(jq -r '.out_codec' <<<"$row")
    lang=$(jq -r '.language' <<<"$row")
    title=$(jq -r '.title // empty' <<<"$row")
    disp=$(jq -r '.disposition' <<<"$row")
    if [[ $out_codec != copy ]]; then
      FF_CMD+=(-c:s:"$i" "$out_codec")
    fi
    FF_CMD+=(-metadata:s:s:"$i" "language=${lang}" -disposition:s:"$i" "$disp")
    if [[ -n $title ]]; then
      FF_CMD+=(-metadata:s:s:"$i" "title=${title}")
    fi
    i=$((i + 1))
  done < <(jq -c '.subtitles[]?' <<<"$PLAN")

  FF_CMD+=(-f matroska)
}

log_plan() {
  {
    printf '== %s\n' "$JOB_INPUT"
    printf '   dest: %s\n' "$JOB_DEST"
    jq -r \
      --arg action "$JOB_ACTION" \
      --arg qp "$JOB_QP" \
      --arg downscale "$JOB_DOWNSCALE" \
      '
        "   video: " + $action
          + (if $action == "encode" then
              " hevc_vaapi main10 qp " + $qp
              + (if $downscale == "1" then " downscale 1080p" else " keep resolution" end)
            else
              " " + (.video.codec // "?")
            end)
          + " " + ((.video.width // 0) | tostring) + "x" + ((.video.height // 0) | tostring),
        (.audio[]? | "   audio: " + .action + " " + .language + " " + (.codec // "aac")
          + " " + ((.channels // 0) | tostring) + "ch " + .role + " <- #" + (.index | tostring)),
        (.subtitles[]? | "   sub: " + .language + " " + .codec + " " + .role + " " + .kind
          + (if .default then " default" else "" end)
          + (if .forced then " forced" else "" end)),
        (.dropped_audio[]? | "   drop audio: " + (.language // "?") + " " + (.codec // "?") + " (" + .reason + ")"),
        (.dropped_subtitles[]? | "   drop sub: " + (.language // "?") + " " + (.codec // "?") + " (" + .reason + ")"),
        (.warnings[]? | "   warn: " + .)
      ' <<<"$PLAN"
  } >&2
}

validate_output() {
  local file=$1
  local out_json in_dur out_dur
  [[ -s $file ]] || return 1
  out_json=$(ffprobe -v error -show_format -show_streams -print_format json -- "$file") || return 1
  jq -e --argjson plan "$PLAN" --arg action "$JOB_ACTION" '
    def audios: [.streams[] | select(.codec_type == "audio")];
    def videos: [
      .streams[]
      | select(.codec_type == "video" and ((.disposition.attached_pic // 0) != 1))
    ];
    (videos | length) >= 1
    and (
      if $action == "encode" then videos[0].codec_name == "hevc"
      else videos[0].codec_name == $plan.video.codec
      end
    )
    and (($plan.audio | length) == 0 or (audios | length) >= 1)
    and (
      (($plan.audio | map(select(.role == "stereo")) | length) == 0)
      or (audios | any(.channels == 2))
    )
    and (
      (($plan.audio | map(select(.action == "aac")) | length) == 0)
      or (audios | any(.codec_name == "aac" and .channels == 2))
    )
    and (
      (($plan.audio | map(select(.role == "surround")) | length) == 0)
      or (audios | any(.channels > 2))
    )
  ' <<<"$out_json" >/dev/null || return 1

  in_dur=$(jq -r '.format.duration // empty' <<<"$PROBE")
  out_dur=$(jq -r '.format.duration // empty' <<<"$out_json")
  if [[ -n $in_dur && -n $out_dur ]]; then
    jq -e -n --arg i "$in_dur" --arg o "$out_dur" '
      ($i | tonumber) as $i
      | ($o | tonumber) as $o
      | (($i - $o) | fabs) as $d
      | ($i * 0.005) as $pct
      | (if $pct < 2 then 2 elif $pct > 15 then 15 else $pct end) as $tol
      | $d <= $tol
    ' >/dev/null || return 1
  fi
}

cleanup_tmp() {
  if [[ -n ${tmp_file:-} && -e ${tmp_file} ]]; then
    rm -f -- "$tmp_file"
  fi
  tmp_file=
}

attempt() {
  local decode_mode=$1
  local dest_dir
  build_cmd "$decode_mode"
  dest_dir=$(dirname -- "$JOB_DEST")
  mkdir -p -- "$dest_dir"
  tmp_file=$(mktemp --tmpdir="$dest_dir" ".$(basename -- "$JOB_DEST").XXXXXX.plex-media-tmp")
  log "writing ${JOB_DEST}"
  if ! "${FF_CMD[@]}" -y "$tmp_file"; then
    cleanup_tmp
    return 1
  fi
  if ! validate_output "$tmp_file"; then
    log "error: ${JOB_DEST} failed validation and was not kept"
    cleanup_tmp
    return 1
  fi
  if ! mv -f -- "$tmp_file" "$JOB_DEST"; then
    cleanup_tmp
    return 1
  fi
  tmp_file=
  chgrp --reference="$dest_dir" -- "$JOB_DEST" 2>/dev/null || true
  chmod g+rw -- "$JOB_DEST" || true
  if [[ $JOB_REPLACE -eq 1 && -e $JOB_INPUT && ! $JOB_INPUT -ef $JOB_DEST ]]; then
    rm -f -- "$JOB_INPUT"
  fi
}

run_job() {
  local video_mode=$3
  local codec decode_mode err
  JOB_INPUT=$(realpath -m -- "$1")
  JOB_DEST=$(realpath -m -- "$2")
  JOB_QP=$4
  JOB_DOWNSCALE=$5
  JOB_AUDIO_MODE=$6
  JOB_REPLACE=$7

  PROBE=$(ffprobe -v error -print_format json -show_format -show_streams -- "$JOB_INPUT") || {
    log "error: ffprobe failed: ${JOB_INPUT}"
    return 1
  }
  PLAN=$(printf '%s' "$PROBE" | plan_streams "$JOB_AUDIO_MODE") || {
    log "error: could not plan streams: ${JOB_INPUT}"
    return 1
  }
  err=$(jq -r '.error // empty' <<<"$PLAN")
  if [[ -n $err ]]; then
    log "error: ${err}: ${JOB_INPUT}"
    return 1
  fi

  JOB_ACTION=$video_mode
  codec=$(jq -r '.video.codec // empty' <<<"$PLAN")
  if [[ $JOB_ACTION == auto ]]; then
    if [[ $force -eq 0 && ($codec == hevc || $codec == h265) ]]; then
      JOB_ACTION=copy
    else
      JOB_ACTION=encode
    fi
  fi

  log_plan

  if [[ -e $JOB_DEST && ! $JOB_DEST -ef $JOB_INPUT && $force -eq 0 ]]; then
    log "skip: ${JOB_DEST} exists (pass --force to overwrite)"
    return 10
  fi

  decode_mode=copy
  if [[ $JOB_ACTION == encode ]]; then
    case $codec in
      h264 | hevc | h265 | av1) decode_mode=hw ;;
      *) decode_mode=sw ;;
    esac
    if [[ ! -e $vaapi_device ]]; then
      if [[ $dry_run -eq 1 ]]; then
        log "warn: VAAPI device ${vaapi_device} is not present"
      else
        log "error: VAAPI device ${vaapi_device} is not present"
        return 1
      fi
    fi
  fi

  if [[ $dry_run -eq 1 ]]; then
    build_cmd "$decode_mode"
    print_cmd "${FF_CMD[@]}" "$JOB_DEST"
    log "dry-run: ${JOB_DEST} is written via a temp file and kept only if it validates"
    return 0
  fi

  if [[ $JOB_ACTION == encode && $decode_mode == hw ]]; then
    if ! attempt hw; then
      log "warn: VAAPI decode failed for ${JOB_INPUT}; retrying with software decode"
      cleanup_tmp
      attempt sw
    fi
  else
    attempt "$decode_mode"
  fi
}

process_standard() {
  local input=$1 dest q
  dest=$(in_place_dest "$input")
  q=$(qp_for_mode "$mode")
  run_job "$input" "$dest" auto "$q" 0 library 1
}

process_4k() {
  local input=$1 cleaned wh width height deriv src q status
  wh=$(video_geometry "$input") || {
    log "error: could not read video size: ${input}"
    return 1
  }
  width=${wh%x*}
  height=${wh#*x}
  cleaned=$(in_place_dest "$input")
  if run_job "$input" "$cleaned" copy "" 0 library 1; then
    :
  else
    return $?
  fi
  if ((width <= 1920 && height <= 1080)); then
    log "skip 1080p copy: ${input} is ${width}x${height}"
    return 0
  fi
  deriv=$(derivative_dest "$input")
  q=$(qp_for_mode 4k)
  if [[ $dry_run -eq 1 ]]; then
    src=$input
  else
    src=$cleaned
  fi
  if run_job "$src" "$deriv" encode "$q" 1 stereo 0; then
    :
  else
    status=$?
    if [[ $status -eq 10 ]]; then
      return 0
    fi
    return "$status"
  fi
}

process_file() {
  local input=$1
  case $mode in
    4k) process_4k "$input" ;;
    1080p | tv) process_standard "$input" ;;
    *) die "mode must be 4k, 1080p, or tv" ;;
  esac
}

add_keep_langs() {
  local raw=${1//[[:space:]]/}
  local IFS=','
  local -a parts=()
  local part
  read -r -a parts <<<"$raw"
  for part in "${parts[@]}"; do
    [[ -n $part ]] && keep_langs+=("$part")
  done
}

gather() {
  local path=$1
  if [[ ! -e $path ]]; then
    log "error: not found: ${path}"
    return 1
  fi
  if [[ -d $path ]]; then
    local outroot f rp base
    outroot=$(realpath -m -- "$dir_1080")
    while IFS= read -r -d '' f; do
      base=$(basename -- "$f")
      [[ $base == *.plex-media-tmp ]] && continue
      is_media "$f" || continue
      rp=$(realpath -m -- "$f")
      case $rp in
        "$outroot" | "$outroot"/*) continue ;;
      esac
      MEDIA+=("$rp")
    done < <(find "$path" -type f -print0)
  else
    MEDIA+=("$(realpath -m -- "$path")")
  fi
}

sort_media() {
  if [[ ${#MEDIA[@]} -eq 0 ]]; then
    return 0
  fi
  local -a sorted=() uniq=()
  local f prev=
  while IFS= read -r -d '' f; do
    sorted+=("$f")
  done < <(printf '%s\0' "${MEDIA[@]}" | sort -z)
  for f in "${sorted[@]}"; do
    if [[ $f != "$prev" ]]; then
      uniq+=("$f")
    fi
    prev=$f
  done
  MEDIA=("${uniq[@]}")
}

parse_args() {
  while [[ $# -gt 0 ]]; do
    case $1 in
      -h | --help)
        usage
        exit 0
        ;;
      -n | --dry-run)
        dry_run=1
        shift
        ;;
      -f | --force)
        force=1
        shift
        ;;
      --keep-lang)
        [[ $# -ge 2 ]] || die "--keep-lang needs a language code"
        add_keep_langs "$2"
        shift 2
        ;;
      --keep-lang=*)
        add_keep_langs "${1#*=}"
        shift
        ;;
      --image-subs)
        [[ $# -ge 2 ]] || die "--image-subs needs auto, keep, or drop"
        image_subs=$2
        shift 2
        ;;
      --image-subs=*)
        image_subs=${1#*=}
        shift
        ;;
      --1080p-dir)
        [[ $# -ge 2 ]] || die "--1080p-dir needs a directory"
        dir_1080=$2
        shift 2
        ;;
      --1080p-dir=*)
        dir_1080=${1#*=}
        shift
        ;;
      --movies-root)
        [[ $# -ge 2 ]] || die "--movies-root needs a directory"
        movies_root=$2
        shift 2
        ;;
      --movies-root=*)
        movies_root=${1#*=}
        shift
        ;;
      --vaapi-device)
        [[ $# -ge 2 ]] || die "--vaapi-device needs a path"
        vaapi_device=$2
        shift 2
        ;;
      --vaapi-device=*)
        vaapi_device=${1#*=}
        shift
        ;;
      --qp)
        [[ $# -ge 2 ]] || die "--qp needs a number"
        qp=$2
        shift 2
        ;;
      --qp=*)
        qp=${1#*=}
        shift
        ;;
      --)
        shift
        while [[ $# -gt 0 ]]; do
          positional+=("$1")
          shift
        done
        ;;
      -*)
        die "unknown option: $1"
        ;;
      *)
        positional+=("$1")
        shift
        ;;
    esac
  done

  [[ ${#positional[@]} -ge 1 ]] || die "missing mode (4k, 1080p, or tv)"
  mode=${positional[0]}
  case $mode in
    4k | 1080p | tv) ;;
    *) die "mode must be 4k, 1080p, or tv" ;;
  esac
  [[ ${#positional[@]} -ge 2 ]] || die "at least one input file or directory is required"
  inputs=("${positional[@]:1}")

  case $image_subs in
    auto | keep | drop) ;;
    *) die "--image-subs must be auto, keep, or drop" ;;
  esac
  if [[ -n $qp ]]; then
    if [[ ! $qp =~ ^[0-9]+$ ]] || ((qp < 0 || qp > 51)); then
      die "--qp must be an integer from 0 to 51"
    fi
  fi
  [[ -n $dir_1080 ]] || die "--1080p-dir must not be empty"
  [[ -n $movies_root ]] || die "--movies-root must not be empty"
  [[ -n $vaapi_device ]] || die "--vaapi-device must not be empty"
}

main() {
  local path f status
  parse_args "$@"
  resolve_plan_jq
  if [[ ${#keep_langs[@]} -eq 0 ]]; then
    keep_json='[]'
  else
    keep_json=$(printf '%s\n' "${keep_langs[@]}" | jq -Rsc 'split("\n") | map(select(length > 0))')
  fi
  : "${LIBVA_DRIVER_NAME:=radeonsi}"
  : "${LIBVA_DRIVERS_PATH:=/run/opengl-driver/lib/dri}"
  export LIBVA_DRIVER_NAME LIBVA_DRIVERS_PATH
  umask 0002
  trap cleanup_tmp EXIT

  for path in "${inputs[@]}"; do
    gather "$path" || return 1
  done
  sort_media
  if [[ ${#MEDIA[@]} -eq 0 ]]; then
    log "error: no media files found"
    return 1
  fi

  for f in "${MEDIA[@]}"; do
    if process_file "$f"; then
      ok_count=$((ok_count + 1))
    else
      status=$?
      if [[ $status -eq 10 ]]; then
        skip_count=$((skip_count + 1))
      else
        fail_count=$((fail_count + 1))
      fi
    fi
  done

  log "done: ${ok_count} converted, ${skip_count} skipped, ${fail_count} failed"
  [[ $fail_count -eq 0 ]]
}

if [[ ${BASH_SOURCE[0]} == "$0" ]]; then
  main "$@"
fi
