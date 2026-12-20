defmodule Fleetms.ProjectImportTest do
  use ExUnit.Case, async: true

  test "arabic headers parse and blank cells do not shift columns" do
    csv = """
    رقم المشروع,اسم المشروع,المدينة,مسؤول المشروع,البريد الإلكتروني,رقم الجوال,الحالة
    001,مشروع الكهرباء,جدة,أحمد,ahmed@example.com,0500000000,نشط
    002,مشروع المياه,,,,,مكتمل
    """

    assert {:ok, [row1, row2]} = Fleetms.ProjectImport.parse("projects.csv", csv)
    assert row1[:project_code] == "001"
    assert row1[:name] == "مشروع الكهرباء"
    assert row1[:city] == "جدة"
    assert row1[:contact_person] == "أحمد"
    assert row1[:email] == "ahmed@example.com"
    assert row1[:mobile] == "0500000000"
    assert row1[:status] == "نشط"
    assert row2[:project_code] == "002"
    assert row2[:status] == "مكتمل"
  end

  test "english headers and template" do
    assert Fleetms.ProjectImport.template_csv() =~
             "project_code,name,city,contact_person,email,mobile,status"

    assert {:ok, [row]} =
             Fleetms.ProjectImport.parse(
               "projects.csv",
               "Project Number,Project Name,City,Contact Person,Email,Mobile,Status\n003,Water,Riyadh,Sara,sara@example.com,0502,on hold\n"
             )

    assert row[:project_code] == "003"
    assert row[:name] == "Water"
    assert row[:status] == "on hold"
  end
end
