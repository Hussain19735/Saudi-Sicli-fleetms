defmodule Fleetms.DriverImportTest do
  use ExUnit.Case, async: true

  test "arabic headers parse and blank cells do not shift columns" do
    csv = """
    اسم السائق,الرقم الوظيفي,رقم الجوال,المدينة,رقم المشروع,رقم المركبة
    أحمد سائق,1001,0500000000,جدة,001,V-001
    محمد سائق,,0501111111,,,
    """

    assert {:ok, [row1, row2]} = Fleetms.DriverImport.parse("drivers.csv", csv)
    assert row1[:name] == "أحمد سائق"
    assert row1[:employee_number] == "1001"
    assert row1[:city] == "جدة"
    assert row1[:project] == "001"
    assert row1[:vehicle] == "V-001"
    assert row2[:name] == "محمد سائق"
    assert row2[:mobile] == "0501111111"
  end

  test "english headers and template" do
    assert Fleetms.DriverImport.template_csv() =~ "name,employee_number,mobile,city,project,vehicle"

    assert {:ok, [row]} =
             Fleetms.DriverImport.parse(
               "drivers.csv",
               "Driver Name,Employee Number,Mobile,City,Project,Plate\nSara,2002,0502,Riyadh,002,ABC 1234\n"
             )

    assert row[:name] == "Sara"
    assert row[:vehicle] == "ABC 1234"
  end
end
