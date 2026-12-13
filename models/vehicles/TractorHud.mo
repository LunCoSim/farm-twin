model TractorHud "Holds the values the tractor's head-up display shows"
  input Real wheel = 0, pedal = 0;
  input Real velocity_x = 0, velocity_z = 0;
  input Real position_x = 0, position_z = 0;
  input Real quat_w = 1, quat_y = 0;
  output Real displayed;
equation
  displayed = 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={185,90,30}, fillColor={252,237,224}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Tractor display", textColor={185,90,30}),
    Text(extent={{-90,-40},{90,-14}}, textString="vehicle", textColor={95,105,125})}));
end TractorHud;
