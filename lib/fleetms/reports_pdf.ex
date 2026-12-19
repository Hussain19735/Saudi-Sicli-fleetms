defmodule Fleetms.Reports.Pdf do
  @moduledoc """
  Minimal server-side PDF generator for report tables (A4 landscape),
  with an embedded Arabic font and Arabic shaping, so reports download
  as a real PDF on iOS/in-app browsers where window.print() is blocked.
  """

  # A4 landscape
  @page_w 842
  @page_h 595
  @margin 36
  @header_h 24
  @row_h 19

  @doc """
  Builds a PDF binary from a title, headers and rows (lists of cells).
  Options: :rtl (boolean), :subtitle (string).
  """
  def build(title, headers, rows, opts \\ []) do
    rtl = Keyword.get(opts, :rtl, true)
    subtitle = Keyword.get(opts, :subtitle, "")

    font = %{
      arabic: parse_font(Fleetms.Reports.PdfFont.font_binary()),
      latin: parse_font(Fleetms.Reports.PdfFont.latin_font_binary())
    }

    col_widths = column_widths(headers, rows)
    rows_per_page = rows_per_page()
    pages = Enum.chunk_every(rows, rows_per_page)
    pages = if pages == [], do: [[]], else: pages
    total = length(pages)

    contents =
      pages
      |> Enum.with_index(1)
      |> Enum.map(fn {page_rows, page_no} ->
        page_content(font, title, subtitle, headers, page_rows, col_widths, rtl, page_no, total)
      end)

    assemble(font, contents)
  end

  defp rows_per_page do
    usable = @page_h - @margin * 2 - 58 - @header_h - 22
    max(div(trunc(usable), @row_h), 1)
  end

  defp column_widths(headers, rows) do
    weights =
      headers
      |> Enum.with_index()
      |> Enum.map(fn {header, idx} ->
        max_len =
          rows
          |> Enum.take(200)
          |> Enum.map(fn row -> row |> Enum.at(idx) |> to_string() |> String.length() end)
          |> Enum.max(fn -> 0 end)

        header |> to_string() |> String.length() |> max(min(max_len, 28)) |> max(6)
      end)

    total = Enum.sum(weights)
    usable = @page_w - @margin * 2
    Enum.map(weights, fn w -> usable * w / total end)
  end

  # --- page drawing -------------------------------------------------------

  defp page_content(font, title, subtitle, headers, rows, col_widths, rtl, page_no, total) do
    top = @page_h - @margin
    usable = @page_w - @margin * 2

    title_x = if rtl, do: @margin + usable - text_width(font, title, 17), else: @margin

    ops = [
      text_op(font, title, title_x, top - 6, 17, {0.72, 0.05, 0.09}),
      text_op(font, subtitle, subtitle_x(font, subtitle, rtl), top - 26, 9.5, {0.35, 0.35, 0.35})
    ]

    header_y = top - 40 - @header_h

    ops =
      ops ++
        [rect_op(@margin, header_y, usable, @header_h, {0.72, 0.05, 0.09})] ++
        row_text_ops(font, headers, col_widths, header_y + 8, 9.5, {1, 1, 1}, rtl)

    {row_ops, _} =
      Enum.map_reduce(Enum.with_index(rows), header_y, fn {row, idx}, y ->
        row_y = y - @row_h
        bg = if rem(idx, 2) == 0, do: {1, 1, 1}, else: {0.96, 0.96, 0.97}

        ops =
          [rect_op(@margin, row_y, usable, @row_h, bg)] ++
            row_text_ops(font, row, col_widths, row_y + 6, 9, {0.12, 0.12, 0.12}, rtl)

        {ops, row_y}
      end)

    footer = "Saudi Sicli Fleet — Designed and Developed by Engineer Hussain Bashaik"
    page_label = "#{page_no} / #{total}"

    ops =
      ops ++
        List.flatten(row_ops) ++
        [
          text_op(font, footer, @margin, @margin - 16, 8, {0.45, 0.45, 0.45}),
          text_op(
            font,
            page_label,
            @margin + usable - text_width(font, page_label, 8),
            @margin - 16,
            8,
            {0.45, 0.45, 0.45}
          )
        ]

    Enum.join(ops, "\n")
  end

  defp subtitle_x(font, subtitle, rtl) do
    if rtl,
      do: @margin + (@page_w - @margin * 2) - text_width(font, subtitle, 9.5),
      else: @margin
  end

  defp row_text_ops(font, cells, col_widths, y, size, color, rtl) do
    # Column x positions left-to-right; in RTL the first column is rightmost.
    positions =
      col_widths
      |> Enum.scan(@margin, fn w, x -> x + w end)
      |> then(fn ends -> [@margin | Enum.drop(ends, -1)] end)

    cells
    |> Enum.with_index()
    |> Enum.map(fn {cell, idx} ->
      col_idx = if rtl, do: length(col_widths) - 1 - idx, else: idx
      x = Enum.at(positions, col_idx)
      w = Enum.at(col_widths, col_idx)
      text = cell |> to_string() |> truncate(font, w - 10, size)

      text_x =
        if rtl or arabic?(text) do
          x + w - 5 - text_width(font, text, size)
        else
          x + 5
        end

      text_op(font, text, text_x, y, size, color)
    end)
  end

  defp truncate(text, font, max_width, size) do
    if text_width(font, text, size) <= max_width do
      text
    else
      text
      |> String.graphemes()
      |> Enum.reduce_while("", fn g, acc ->
        if text_width(font, acc <> g <> "…", size) <= max_width,
          do: {:cont, acc <> g},
          else: {:halt, acc}
      end)
      |> Kernel.<>("…")
    end
  end

  defp rect_op(x, y, w, h, {r, g, b}) do
    "#{num(r)} #{num(g)} #{num(b)} rg #{num(x)} #{num(y)} #{num(w)} #{num(h)} re f"
  end

  defp text_op(font, text, x, y, size, {r, g, b}) do
    {ops, _x} =
      text
      |> visual_codepoints()
      |> Enum.chunk_by(fn cp -> font_for(font, cp) end)
      |> Enum.map_reduce(x, fn run, run_x ->
        which = font_for(font, hd(run))
        f = Map.fetch!(font, which)
        name = if which == :arabic, do: "F1", else: "F2"

        hex =
          Enum.map_join(run, "", fn cp ->
            f.cmap |> Map.get(cp, 0) |> Integer.to_string(16) |> String.pad_leading(4, "0")
          end)

        op =
          "BT /#{name} #{num(size)} Tf #{num(r)} #{num(g)} #{num(b)} rg " <>
            "#{num(run_x)} #{num(y)} Td <#{hex}> Tj ET"

        {op, run_x + run_width(font, run, size)}
      end)

    Enum.join(ops, "\n")
  end

  defp font_for(font, cp) do
    if Map.has_key?(font.arabic.cmap, cp), do: :arabic, else: :latin
  end

  defp run_width(font, cps, size) do
    Enum.reduce(cps, 0, fn cp, acc ->
      f = Map.fetch!(font, font_for(font, cp))
      gid = Map.get(f.cmap, cp, 0)
      acc + Map.get(f.widths, gid, 500) * size / f.units_per_em
    end)
  end

  defp text_width(font, text, size), do: run_width(font, visual_codepoints(text), size)

  defp num(n) when is_integer(n), do: Integer.to_string(n)
  defp num(n), do: :erlang.float_to_binary(n * 1.0, decimals: 2)

  # --- Arabic shaping + simple bidi --------------------------------------
  # Presentation forms: {isolated, final, initial, medial}; nil = no form.
  @forms %{
    0x0621 => {0xFE80, nil, nil, nil},
    0x0622 => {0xFE81, 0xFE82, nil, nil},
    0x0623 => {0xFE83, 0xFE84, nil, nil},
    0x0624 => {0xFE85, 0xFE86, nil, nil},
    0x0625 => {0xFE87, 0xFE88, nil, nil},
    0x0626 => {0xFE89, 0xFE8A, 0xFE8B, 0xFE8C},
    0x0627 => {0xFE8D, 0xFE8E, nil, nil},
    0x0628 => {0xFE8F, 0xFE90, 0xFE91, 0xFE92},
    0x0629 => {0xFE93, 0xFE94, nil, nil},
    0x062A => {0xFE95, 0xFE96, 0xFE97, 0xFE98},
    0x062B => {0xFE99, 0xFE9A, 0xFE9B, 0xFE9C},
    0x062C => {0xFE9D, 0xFE9E, 0xFE9F, 0xFEA0},
    0x062D => {0xFEA1, 0xFEA2, 0xFEA3, 0xFEA4},
    0x062E => {0xFEA5, 0xFEA6, 0xFEA7, 0xFEA8},
    0x062F => {0xFEA9, 0xFEAA, nil, nil},
    0x0630 => {0xFEAB, 0xFEAC, nil, nil},
    0x0631 => {0xFEAD, 0xFEAE, nil, nil},
    0x0632 => {0xFEAF, 0xFEB0, nil, nil},
    0x0633 => {0xFEB1, 0xFEB2, 0xFEB3, 0xFEB4},
    0x0634 => {0xFEB5, 0xFEB6, 0xFEB7, 0xFEB8},
    0x0635 => {0xFEB9, 0xFEBA, 0xFEBB, 0xFEBC},
    0x0636 => {0xFEBD, 0xFEBE, 0xFEBF, 0xFEC0},
    0x0637 => {0xFEC1, 0xFEC2, 0xFEC3, 0xFEC4},
    0x0638 => {0xFEC5, 0xFEC6, 0xFEC7, 0xFEC8},
    0x0639 => {0xFEC9, 0xFECA, 0xFECB, 0xFECC},
    0x063A => {0xFECD, 0xFECE, 0xFECF, 0xFED0},
    0x0641 => {0xFED1, 0xFED2, 0xFED3, 0xFED4},
    0x0642 => {0xFED5, 0xFED6, 0xFED7, 0xFED8},
    0x0643 => {0xFED9, 0xFEDA, 0xFEDB, 0xFEDC},
    0x0644 => {0xFEDD, 0xFEDE, 0xFEDF, 0xFEE0},
    0x0645 => {0xFEE1, 0xFEE2, 0xFEE3, 0xFEE4},
    0x0646 => {0xFEE5, 0xFEE6, 0xFEE7, 0xFEE8},
    0x0647 => {0xFEE9, 0xFEEA, 0xFEEB, 0xFEEC},
    0x0648 => {0xFEED, 0xFEEE, nil, nil},
    0x0649 => {0xFEEF, 0xFEF0, nil, nil},
    0x064A => {0xFEF1, 0xFEF2, 0xFEF3, 0xFEF4},
    0x0671 => {0xFB50, 0xFB51, nil, nil},
    0x067E => {0xFB56, 0xFB57, 0xFB58, 0xFB59},
    0x0686 => {0xFB7A, 0xFB7B, 0xFB7C, 0xFB7D},
    0x0698 => {0xFB8A, 0xFB8B, nil, nil},
    0x06AF => {0xFB92, 0xFB93, 0xFB94, 0xFB95},
    0x06CC => {0xFBFC, 0xFBFD, 0xFBFE, 0xFBFF}
  }

  @lam_alef %{
    0x0622 => {0xFEF5, 0xFEF6},
    0x0623 => {0xFEF7, 0xFEF8},
    0x0625 => {0xFEF9, 0xFEFA},
    0x0627 => {0xFEFB, 0xFEFC}
  }

  defp arabic?(text),
    do: String.match?(text, ~r/[\x{0600}-\x{06FF}\x{FB50}-\x{FDFF}\x{FE70}-\x{FEFF}]/u)

  @doc false
  def visual_codepoints(text) do
    text = to_string(text)

    if arabic?(text) do
      # Group consecutive same-direction words into runs so multi-word
      # Latin phrases keep their order inside Arabic text.
      text
      |> String.split(~r/\s+/u, trim: true)
      |> Enum.chunk_by(&arabic?/1)
      |> Enum.reverse()
      |> Enum.flat_map(fn run ->
        words =
          if arabic?(hd(run)) do
            run
            |> Enum.reverse()
            |> Enum.map(fn word -> word |> shape_word() |> Enum.reverse() end)
          else
            Enum.map(run, &String.to_charlist/1)
          end

        words
        |> Enum.intersperse([?\s])
        |> List.flatten()
        |> Kernel.++([?\s])
      end)
      |> Enum.drop(-1)
    else
      String.to_charlist(text)
    end
  end

  defp shape_word(word) do
    cps = word |> String.to_charlist() |> merge_lam_alef()
    indexed = Enum.with_index(cps)

    Enum.map(indexed, fn {cp, idx} ->
      cond do
        # Lam-alef ligature: use final form when joined from previous letter.
        cp in [0xFEF5, 0xFEF7, 0xFEF9, 0xFEFB] ->
          if dual?(neighbor(cps, idx, -1)), do: cp + 1, else: cp

        true ->
          shape_letter(cps, cp, idx)
      end
    end)
  end

  defp shape_letter(cps, cp, idx) do
    case Map.get(@forms, cp) do
      nil ->
        cp

      {isolated, final, initial, medial} ->
        prev = neighbor(cps, idx, -1)
        next = neighbor(cps, idx, 1)
        joins_prev = dual?(prev) and not is_nil(final)
        joins_next = dual?(cp) and joins_to?(next)

        cond do
          joins_prev and joins_next -> medial || final || isolated
          joins_prev -> final || isolated
          joins_next -> initial || isolated
          true -> isolated
        end
    end
  end

  defp merge_lam_alef([0x0644, alef | rest]) when is_map_key(@lam_alef, alef) do
    # Isolated form; shape_word upgrades to final form when joined.
    {isolated, _final} = @lam_alef[alef]
    [isolated | merge_lam_alef(rest)]
  end

  defp merge_lam_alef([cp | rest]), do: [cp | merge_lam_alef(rest)]
  defp merge_lam_alef([]), do: []

  defp neighbor(cps, idx, dir) do
    case Enum.at(cps, idx + dir) do
      nil -> nil
      cp when cp in 0x064B..0x0652 or cp == 0x0670 -> neighbor(cps, idx + dir, dir)
      cp -> cp
    end
  end

  # Dual-joining: has initial/medial forms (or is lam-alef ligature: right-joining only).
  defp dual?(nil), do: false

  defp dual?(cp) do
    case Map.get(@forms, cp) do
      {_, _, initial, _} -> not is_nil(initial)
      nil -> false
    end
  end

  defp joins_to?(nil), do: false

  defp joins_to?(cp) do
    cond do
      cp in 0xFEF5..0xFEFC -> true
      true -> match?({_, final, _, _} when not is_nil(final), Map.get(@forms, cp))
    end
  end

  # --- TTF parsing (cmap format 4 + hmtx) --------------------------------

  defp parse_font(binary) do
    <<_sfnt::32, num_tables::16, _::48, rest::binary>> = binary

    tables =
      for i <- 0..(num_tables - 1), into: %{} do
        <<tag::binary-size(4), _checksum::32, offset::32, length::32>> =
          binary_part(rest, i * 16, 16)

        {tag, binary_part(binary, offset, length)}
      end

    <<_::binary-size(18), units_per_em::16, _::binary>> = tables["head"]
    <<_::binary-size(34), num_h_metrics::16, _::binary>> = tables["hhea"]
    <<_::binary-size(4), num_glyphs::16, _::binary>> = tables["maxp"]

    widths =
      for gid <- 0..(num_glyphs - 1), into: %{} do
        metric_idx = min(gid, num_h_metrics - 1)
        <<advance::16, _lsb::16>> = binary_part(tables["hmtx"], metric_idx * 4, 4)
        {gid, advance}
      end

    %{
      binary: binary,
      cmap: parse_cmap(tables["cmap"]),
      widths: widths,
      units_per_em: units_per_em,
      num_glyphs: num_glyphs
    }
  end

  defp parse_cmap(cmap) do
    <<_version::16, num_tables::16, rest::binary>> = cmap

    subtable =
      Enum.find_value(0..(num_tables - 1), fn i ->
        <<platform::16, _encoding::16, offset::32>> = binary_part(rest, i * 8, 8)
        <<format::16, _::binary>> = binary_part(cmap, offset, 2)

        if platform in [0, 3] and format == 4,
          do: binary_part(cmap, offset, byte_size(cmap) - offset)
      end)

    <<4::16, _length::16, _language::16, seg_count_x2::16, _::48, segments::binary>> = subtable
    seg_count = div(seg_count_x2, 2)

    end_codes = read_u16s(segments, 0, seg_count)
    start_codes = read_u16s(segments, seg_count * 2 + 2, seg_count)
    id_deltas = read_i16s(segments, seg_count * 4 + 2, seg_count)
    range_offset_pos = seg_count * 6 + 2
    id_range_offsets = read_u16s(segments, range_offset_pos, seg_count)

    Enum.zip([start_codes, end_codes, id_deltas, id_range_offsets])
    |> Enum.with_index()
    |> Enum.reduce(%{}, fn {{start_code, end_code, delta, range_offset}, seg_idx}, acc ->
      if start_code == 0xFFFF do
        acc
      else
        Enum.reduce(start_code..end_code, acc, fn cp, acc ->
          gid =
            if range_offset == 0 do
              rem(cp + delta, 65_536)
            else
              glyph_pos = range_offset_pos + seg_idx * 2 + range_offset + (cp - start_code) * 2
              <<g::16>> = binary_part(segments, glyph_pos, 2)
              if g == 0, do: 0, else: rem(g + delta, 65_536)
            end

          if gid > 0, do: Map.put(acc, cp, gid), else: acc
        end)
      end
    end)
  end

  defp read_u16s(binary, offset, count) do
    for i <- 0..(count - 1) do
      <<v::16>> = binary_part(binary, offset + i * 2, 2)
      v
    end
  end

  defp read_i16s(binary, offset, count) do
    for i <- 0..(count - 1) do
      <<v::signed-16>> = binary_part(binary, offset + i * 2, 2)
      v
    end
  end

  # --- PDF assembly --------------------------------------------------------

  defp assemble(font, contents) do
    page_count = length(contents)
    # 1 catalog, 2 pages, 3-6 Arabic font, 7-10 Latin font, then pages.
    page_obj = fn i -> 11 + i * 2 end
    content_obj = fn i -> 12 + i * 2 end
    kids = Enum.map_join(0..(page_count - 1), " ", fn i -> "#{page_obj.(i)} 0 R" end)

    objects =
      [
        "<< /Type /Catalog /Pages 2 0 R >>",
        "<< /Type /Pages /Kids [#{kids}] /Count #{page_count} >>"
      ] ++
        font_objects(font.arabic, "NotoNaskhArabic", 4, 5, 6) ++
        font_objects(font.latin, "NotoSans", 8, 9, 10) ++
        Enum.flat_map(Enum.with_index(contents), fn {content, i} ->
          [
            "<< /Type /Page /Parent 2 0 R /MediaBox [0 0 #{@page_w} #{@page_h}] " <>
              "/Resources << /Font << /F1 3 0 R /F2 7 0 R >> >> /Contents #{content_obj.(i)} 0 R >>",
            stream_object(:zlib.compress(content), "/Filter /FlateDecode")
          ]
        end)

    {body, offsets} =
      Enum.reduce(Enum.with_index(objects, 1), {"%PDF-1.4\n%\xE2\xE3\xCF\xD3\n", []}, fn {obj, n},
                                                                                         {acc,
                                                                                          offsets} ->
        {acc <> "#{n} 0 obj\n" <> obj <> "\nendobj\n", offsets ++ [byte_size(acc)]}
      end)

    xref_pos = byte_size(body)
    count = length(objects) + 1

    xref =
      "xref\n0 #{count}\n0000000000 65535 f \n" <>
        Enum.map_join(offsets, "", fn off ->
          "#{String.pad_leading(Integer.to_string(off), 10, "0")} 00000 n \n"
        end)

    body <> xref <> "trailer\n<< /Size #{count} /Root 1 0 R >>\nstartxref\n#{xref_pos}\n%%EOF\n"
  end

  defp font_objects(font, name, cid_obj, desc_obj, file_obj) do
    widths_array =
      font.widths
      |> Enum.sort()
      |> Enum.map_join(" ", fn {_gid, w} ->
        Integer.to_string(round(w * 1000 / font.units_per_em))
      end)

    [
      "<< /Type /Font /Subtype /Type0 /BaseFont /#{name} /Encoding /Identity-H " <>
        "/DescendantFonts [#{cid_obj} 0 R] >>",
      "<< /Type /Font /Subtype /CIDFontType2 /BaseFont /#{name} " <>
        "/CIDSystemInfo << /Registry (Adobe) /Ordering (Identity) /Supplement 0 >> " <>
        "/FontDescriptor #{desc_obj} 0 R /DW 500 /W [0 [#{widths_array}]] >>",
      "<< /Type /FontDescriptor /FontName /#{name} /Flags 4 " <>
        "/FontBBox [0 -300 1000 1100] /Ascent 900 /Descent -300 /CapHeight 700 /StemV 80 " <>
        "/FontFile2 #{file_obj} 0 R >>",
      stream_object(font.binary, "/Length1 #{byte_size(font.binary)}")
    ]
  end

  defp stream_object(data, extra) do
    "<< /Length #{byte_size(data)} #{extra} >>\nstream\n" <> data <> "\nendstream"
  end
end
