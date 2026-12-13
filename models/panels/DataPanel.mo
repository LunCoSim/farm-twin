model DataPanel "Holds what the data screen needs to say which sources are live"
  input Real wind_speed_on = 1, wind_direction_on = 1;
  input Real soil_valid = 0, soil_time_s = 0, rain_valid = 0, rain_time_s = 0;
  input Real wind_valid = 0, wind_time_s = 0, sky_valid = 0;
  input Real soil_sim = 0, rain_sim = 0, wind_mode = 0;
  input Real wind_stamp = -1 "Last weather service sync as mmddhhmm; -1 before the first";
  output Real displayed;
equation
  displayed = 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={70,90,140}, fillColor={232,237,248}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Data sources", textColor={70,90,140}),
    Text(extent={{-90,-40},{90,-14}}, textString="panel", textColor={95,105,125})}));
end DataPanel;
