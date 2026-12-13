model DroneHud "Holds the values the drone's head-up display shows"
  input Real battery_percent = 0, volts = 0, amps = 0, power_w = 0, remaining_min = 0;
  input Real rpm_fl = 0, rpm_fr = 0, rpm_rl = 0, rpm_rr = 0;
  input Real altitude = 0, ground_speed = 0, air_speed = 0, heading_deg = 0;
  input Real position_x = 0, position_z = 0;
  input Real mode = 0, low_battery = 0;
  input Real wind_speed = 0, wind_from_deg = 0, wind_valid = 0, wind_mode = 0;
  input Real wind_hhmm = -1, wind_failed = 0, wind_synced = -1;
  input Real wind_speed_on = 1, wind_direction_on = 1;
  input Real drag_x = 0, drag_z = 0, drag_power_w = 0, holding = 0;
  output Real displayed;
equation
  displayed = 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={185,90,30}, fillColor={252,237,224}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Drone display", textColor={185,90,30}),
    Text(extent={{-90,-40},{90,-14}}, textString="vehicle", textColor={95,105,125})}));
end DroneHud;
