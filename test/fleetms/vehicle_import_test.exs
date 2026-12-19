defmodule Fleetms.VehicleImportTest do
  use ExUnit.Case, async: true

  test "xlsx blank cells do not shift later columns (Key Company owner)" do
    sheet = """
    <worksheet><sheetData>
    <row r="1"><c r="A1" t="inlineStr"><is><t>vehicle_number</t></is></c><c r="B1" t="inlineStr"><is><t>driver</t></is></c><c r="C1" t="inlineStr"><is><t>city</t></is></c><c r="D1" t="inlineStr"><is><t>owner_source</t></is></c><c r="E1" t="inlineStr"><is><t>notes</t></is></c></row>
    <row r="2"><c r="A2"><v>2001</v></c><c r="B2" t="inlineStr" /><c r="C2" t="inlineStr" /><c r="D2" t="inlineStr"><is><t>شركة المفتاح</t></is></c><c r="E2" t="inlineStr"><is><t>سيارة مستأجرة - شركة المفتاح</t></is></c></row>
    </sheetData></worksheet>
    """

    {:ok, {_name, zip}} =
      :zip.create(~c"test.xlsx", [{~c"xl/worksheets/sheet1.xml", sheet}], [:memory])

    assert {:ok, [row]} = Fleetms.VehicleImport.parse("test.xlsx", zip)
    assert row[:vehicle_number] == "2001"
    assert row[:driver] == ""
    assert row[:owner_source] == "شركة المفتاح"
    assert row[:notes] =~ "المفتاح"
  end
end
