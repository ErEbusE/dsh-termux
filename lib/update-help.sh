#!/usr/bin/env bash
# Sourced by scripts/update.sh for interactive help only.

highlight_inline_code() {
  local rest="$1" base="$2" out="" before code
  while [[ "$rest" == *'`'*'`'* ]]; do
    before="${rest%%\`*}"
    rest="${rest#*\`}"
    code="${rest%%\`*}"
    rest="${rest#*\`}"
    out+="${base}${before}${DS_TEXT}${code}${base}"
  done
  out+="${base}${rest}${NC}"
  printf '%s' "$out"
}

style_usage_token() {
  local core="$1" pre="" suf=""
  while [[ "$core" == "["* ]]; do pre+="${DS_DIM}["; core="${core#\[}"; done
  while [[ "$core" == *"]" ]]; do suf="${DS_DIM}]${suf}"; core="${core%]}"; done
  if [ "$core" = "|" ]; then
    printf '%s%s|%s%s' "$pre" "$DS_DIM" "$suf" "$NC"
  elif [[ "$core" == -* ]]; then
    printf '%s%s%s%s%s' "$pre" "$DS_BLUE_300" "$core" "$suf" "$NC"
  elif [[ "$core" =~ ^[A-Z][A-Z0-9_]*$ ]]; then
    printf '%s%s%s%s%s' "$pre" "$DS_ICE" "$core" "$suf" "$NC"
  elif [ "$core" = "node" ] || [ "$core" = "patches" ] || [ "$core" = "check" ] || [ "$core" = "notes" ]; then
    printf '%s%s%s%s%s%s' "$pre" "$BOLD" "$DS_BLUE_300" "$core" "$suf" "$NC"
  else
    printf '%s%s%s%s%s%s' "$pre" "$BOLD" "$DS_TEXT" "$core" "$suf" "$NC"
  fi
}

style_usage_cmd() {
  local cmd="$1" tok out="" styled=""
  for tok in $cmd; do
    styled="$(style_usage_token "$tok")"
    if [ -n "$out" ]; then out+=" "; fi
    out+="$styled"
  done
  printf '%s' "$out"
}

style_flag_spec() {
  local spec="$1" tok out="" part=""
  for tok in $spec; do
    if [[ "$tok" == *, ]]; then
      part="${DS_BLUE_300}${tok%,}${DS_DIM},${NC}"
    elif [[ "$tok" == -* ]]; then
      part="${DS_BLUE_300}${tok}${NC}"
    elif [[ "$tok" =~ ^[A-Z][A-Z0-9_]*$ ]]; then
      part="${DS_ICE}${tok}${NC}"
    else
      part="${DS_TEXT}${tok}${NC}"
    fi
    if [ -n "$out" ]; then out+=" "; fi
    out+="$part"
  done
  printf '%s' "$out"
}

_help_wrap_lines() {
  local text="$1" first_prefix="$2" cont_prefix="$3" first_w="$4" cont_w="$5" base_color="$6"
  [ "$first_w" -lt 12 ] && first_w=12
  [ "$cont_w" -lt 12 ] && cont_w=12
  local word vis_w line="" line_len=0 cur_w="$first_w" prefix="$first_prefix"
  for word in $text; do
    vis_w="${word//\`/}"
    if [ -z "$line" ]; then
      line="$word"
      line_len="${#vis_w}"
    elif [ $(( line_len + 1 + ${#vis_w} )) -le "$cur_w" ]; then
      line+=" $word"
      line_len=$(( line_len + 1 + ${#vis_w} ))
    else
      printf '%s%s\n' "$prefix" "$(highlight_inline_code "$line" "$base_color")"
      prefix="$cont_prefix"
      cur_w="$cont_w"
      line="$word"
      line_len="${#vis_w}"
    fi
  done
  if [ -n "$line" ]; then
    printf '%s%s\n' "$prefix" "$(highlight_inline_code "$line" "$base_color")"
  fi
}

_help_print_usage_cmd() {
  local cmd="$1" first_indent="$2" cont_indent="$3" max_w="$4"
  local -a groups=()
  local tok cur="" depth=0 stripped
  for tok in $cmd; do
    if [ "$depth" -eq 0 ]; then
      cur="$tok"
    else
      cur+=" $tok"
    fi
    stripped="${tok//[^[]/}"
    depth=$(( depth + ${#stripped} ))
    stripped="${tok//[^]]/}"
    depth=$(( depth - ${#stripped} ))
    [ "$depth" -lt 0 ] && depth=0
    if [ "$depth" -eq 0 ]; then
      groups+=("$cur")
      cur=""
    fi
  done
  [ -n "$cur" ] && groups+=("$cur")

  local g first_w cont_w cur_w indent line="" line_len=0 sub
  first_w=$(( max_w - ${#first_indent} ))
  cont_w=$(( max_w - ${#cont_indent} ))
  [ "$first_w" -lt 12 ] && first_w=12
  [ "$cont_w" -lt 12 ] && cont_w=12
  indent="$first_indent"
  cur_w="$first_w"

  for g in "${groups[@]}"; do
    if [ -z "$line" ] && [ "${#g}" -le "$cur_w" ]; then
      line="$g"
      line_len="${#g}"
    elif [ -n "$line" ] && [ $(( line_len + 1 + ${#g} )) -le "$cur_w" ]; then
      line+=" $g"
      line_len=$(( line_len + 1 + ${#g} ))
    else
      if [ -n "$line" ]; then
        printf '%s%s\n' "$indent" "$(style_usage_cmd "$line")"
        indent="$cont_indent"
        cur_w="$cont_w"
        line=""
        line_len=0
      fi
      if [ "${#g}" -le "$cur_w" ]; then
        line="$g"
        line_len="${#g}"
      else
        for sub in $g; do
          if [ -z "$line" ]; then
            line="$sub"
            line_len="${#sub}"
          elif [ $(( line_len + 1 + ${#sub} )) -le "$cur_w" ]; then
            line+=" $sub"
            line_len=$(( line_len + 1 + ${#sub} ))
          else
            printf '%s%s\n' "$indent" "$(style_usage_cmd "$line")"
            indent="$cont_indent"
            cur_w="$cont_w"
            line="$sub"
            line_len="${#sub}"
          fi
        done
      fi
    fi
  done
  if [ -n "$line" ]; then
    printf '%s%s\n' "$indent" "$(style_usage_cmd "$line")"
  fi
}

_help_emit_section() {
  local section="$1" max_w="$2"
  shift 2
  local -a lefts=() rights=()
  local idx=0 n=$(( $# / 2 ))
  [ "$n" -gt 0 ] || return 0
  while [ $# -ge 2 ]; do
    lefts+=("$1")
    rights+=("$2")
    shift 2
  done

  local left right styled_left base_color right_vis pad_len pad right_col cont_pad
  for (( idx = 0; idx < n; idx++ )); do
    left="${lefts[$idx]}"
    right="${rights[$idx]}"
    case "$section" in
      Usage|Examples)
        base_color="$DS_MUTED"
        ;;
      Subcommands)
        base_color="$DS_SUB"
        styled_left="${BOLD}${DS_BLUE_300}${left}${NC}"
        ;;
      Flags)
        base_color="$DS_MUTED"
        styled_left="$(style_flag_spec "$left")"
        ;;
      *)
        base_color="$DS_MUTED"
        styled_left="${DS_TEXT}${left}${NC}"
        ;;
    esac

    if [ "$TERM_COLS" -lt 80 ]; then
      if [ "$section" = "Usage" ] || [ "$section" = "Examples" ]; then
        _help_print_usage_cmd "$left" "  " "    " "$max_w"
      else
        printf '  %s\n' "$styled_left"
      fi
      _help_wrap_lines "$right" "    " "    " $(( max_w - 4 )) $(( max_w - 4 )) "$base_color"
      if [ $(( idx + 1 )) -lt "$n" ]; then printf '\n'; fi
    else
      if [ "$section" = "Usage" ] || [ "$section" = "Examples" ]; then
        right_vis="${right//\`/}"
        if [ "$TERM_COLS" -ge 96 ] && [ $(( 4 + ${#left} + 2 + ${#right_vis} )) -le "$max_w" ]; then
          pad_len=$(( 45 - ${#left} ))
          [ "$pad_len" -lt 2 ] && pad_len=2
          if [ $(( 4 + ${#left} + pad_len + ${#right_vis} )) -le "$max_w" ]; then
            pad="$(printf '%*s' "$pad_len" "")"
          else
            pad="  "
          fi
          printf '    %s%s%s\n' "$(style_usage_cmd "$left")" "$pad" "$(highlight_inline_code "$right" "$base_color")"
        else
          _help_print_usage_cmd "$left" "    " "      " "$max_w"
          _help_wrap_lines "$right" "      " "      " $(( max_w - 6 )) $(( max_w - 6 )) "$base_color"
        fi
      else
        local col_w=20
        if [ "$section" = "Subcommands" ]; then
          col_w=16
        fi
        if [ "${#left}" -lt "$col_w" ]; then
          pad_len=$(( col_w - ${#left} ))
          pad="$(printf '%*s' "$pad_len" "")"
          right_col=$(( 4 + col_w ))
          cont_pad="$(printf '%*s' "$right_col" "")"
          printf '    %s%s' "$styled_left" "$pad"
          _help_wrap_lines "$right" "" "$cont_pad" $(( max_w - right_col )) $(( max_w - right_col )) "$base_color"
        else
          printf '    %s\n' "$styled_left"
          _help_wrap_lines "$right" "      " "      " $(( max_w - 6 )) $(( max_w - 6 )) "$base_color"
        fi
      fi
    fi
  done
}

render_styled_help() {
  local title="${1:-Updater Help}" source_mode="${2:-main}"
  ui_header "$title"
  local max_w=$(( TERM_COLS - 1 ))
  [ "$max_w" -lt 24 ] && max_w=24
  local raw line section="" seen_content=0
  local re_sec='^([A-Za-z]+):$'
  local re_col='^  ([^ ].*[^ ]|[^ ])(  +)(.+)$'
  local re_cont='^    +([^ ].*)$'
  local -a sec_items=()
  local last_idx

  while IFS= read -r raw; do
    if [ "$source_mode" = "main" ]; then
      line="${raw#\#}"
      line="${line# }"
    else
      line="$raw"
    fi
    if [ -z "$line" ]; then
      if [ "${#sec_items[@]}" -gt 0 ]; then
        _help_emit_section "$section" "$max_w" "${sec_items[@]}"
        sec_items=()
      fi
      if [ "$seen_content" = "1" ]; then printf '\n'; fi
      continue
    fi
    seen_content=1
    if [[ "$line" =~ $re_sec ]]; then
      if [ "${#sec_items[@]}" -gt 0 ]; then
        _help_emit_section "$section" "$max_w" "${sec_items[@]}"
        sec_items=()
      fi
      section="${BASH_REMATCH[1]}"
      printf '  %s▸%s %s%s%s%s\n' "$DS_BLUE_450" "$NC" "$BOLD" "$DS_TEXT" "$section" "$NC"
    elif [[ "$line" =~ $re_col ]]; then
      sec_items+=("${BASH_REMATCH[1]}" "${BASH_REMATCH[3]}")
    elif [[ "$line" =~ $re_cont ]] && [ "${#sec_items[@]}" -ge 2 ]; then
      last_idx=$(( ${#sec_items[@]} - 1 ))
      sec_items[last_idx]="${sec_items[$last_idx]} ${BASH_REMATCH[1]}"
    else
      if [ "${#sec_items[@]}" -gt 0 ]; then
        _help_emit_section "$section" "$max_w" "${sec_items[@]}"
        sec_items=()
      fi
      _help_wrap_lines "$line" "  " "  " $(( max_w - 2 )) $(( max_w - 2 )) "$DS_SUB"
    fi
  done < <(emit_help_lines "$source_mode")

  if [ "${#sec_items[@]}" -gt 0 ]; then
    _help_emit_section "$section" "$max_w" "${sec_items[@]}"
  fi

  local docs_url="https://github.com/${REPO}" styled_docs
  styled_docs="$(_format_tty_url "$docs_url")"
  if [ $(( 8 + 19 + ${#REPO} )) -gt "$max_w" ]; then
    printf '\n  %sDocs:%s\n    %s\n\n' "$DS_MUTED" "$NC" "$styled_docs"
  else
    printf '\n  %sDocs:%s %s\n\n' "$DS_MUTED" "$NC" "$styled_docs"
  fi
}
