model DroneElectrical "Power system of the field drone: a 12S battery feeding four ESC and motor pairs and the avionics"
  // Open this file in LunCoSim (Lunica) and switch to the Diagram view to see the schematic.

  model BusCapacitor "DC-link capacitor on the main power bus"
    parameter Real C(unit="F") = 1.0;
    parameter Real v_start(unit="V") = 48.8;
    LunCo.Electrical.Pin p annotation(Placement(transformation(extent={{-10,90},{10,110}})));
    Real v(start=v_start, fixed=true);
  equation
    p.v = v;
    C * der(v) = p.i;
    annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
      Rectangle(extent={{-100,-80},{100,80}}, radius=14, lineColor={110,85,170}, fillColor={238,233,250}, fillPattern=FillPattern.Solid),
      Rectangle(extent={{-42,34},{42,46}}, lineColor={110,85,170}, fillColor={110,85,170}, fillPattern=FillPattern.Solid),
      Rectangle(extent={{-42,8},{42,20}}, lineColor={110,85,170}, fillColor={110,85,170}, fillPattern=FillPattern.Solid),
      Text(extent={{-95,-64},{95,-24}}, textString="bus capacitor", textColor={30,40,60})}));
  end BusCapacitor;

  model EscMotor "Speed controller, brushless motor and propeller that delivers a commanded thrust"
    parameter Real k_thrust = 2.85e-4 "Thrust per angular speed squared, N.s2";
    parameter Real disc_area(unit="m2") = 0.283 "Propeller of 0.6 m diameter";
    parameter Real figure_of_merit = 0.7;
    parameter Real efficiency = 0.82 "Motor and ESC";
    parameter Real idle_w(unit="W") = 8 "Draw while armed";
    Real thrust_n "Thrust asked of this rotor, set by the mixer";
    Real extra_w "Power against air drag";
    Real armed;
    LunCo.Electrical.Pin p annotation(Placement(transformation(extent={{-110,-10},{-90,10}})));
    output Real rpm;
    output Real electric_w;
    output Real current_a;
  equation
    rpm = if armed > 0.5 then max(900, sqrt(max(0, thrust_n) / k_thrust) * 60 / 6.2831853) else 0;
    electric_w = if armed > 0.5 then idle_w + (max(0, thrust_n)^1.5 / sqrt(2 * 1.225 * disc_area) / figure_of_merit + extra_w) / efficiency else 0;
    current_a = electric_w / max(p.v, 20);
    p.i = current_a;
    annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
      Rectangle(extent={{-100,-80},{100,80}}, radius=14, lineColor={185,90,30}, fillColor={253,238,224}, fillPattern=FillPattern.Solid),
      Ellipse(extent={{-34,0},{34,68}}, lineColor={185,90,30}, fillColor={255,255,255}, fillPattern=FillPattern.Solid),
      Ellipse(extent={{-58,28},{0,40}}, lineColor={185,90,30}, fillColor={185,90,30}, fillPattern=FillPattern.Solid),
      Ellipse(extent={{0,28},{58,40}}, lineColor={185,90,30}, fillColor={185,90,30}, fillPattern=FillPattern.Solid),
      Text(extent={{-95,-66},{95,-22}}, textString="%name", textColor={30,40,60})}));
  end EscMotor;

  model Avionics "Flight computer, GPS, radio and camera"
    parameter Real power_w(unit="W") = 18;
    LunCo.Electrical.Pin p annotation(Placement(transformation(extent={{-10,-110},{10,-90}})));
  equation
    p.i = power_w / max(p.v, 20);
    annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
      Rectangle(extent={{-100,-80},{100,80}}, radius=14, lineColor={0,125,115}, fillColor={224,244,241}, fillPattern=FillPattern.Solid),
      Rectangle(extent={{-30,6},{30,62}}, radius=6, lineColor={0,125,115}, fillColor={0,125,115}, fillPattern=FillPattern.Solid),
      Rectangle(extent={{-14,22},{14,46}}, lineColor={255,255,255}, fillColor={255,255,255}, fillPattern=FillPattern.Solid),
      Text(extent={{-95,-64},{95,-24}}, textString="flight computer", textColor={30,40,60})}));
  end Avionics;

  parameter Real arm(unit="m") = 0.52 "Rotor offset from the centre along x and z";
  parameter Real yaw_arm(unit="m") = 0.05 "Propeller reaction torque per thrust";
  parameter Real capacity_wh = 355 "Nameplate energy";
  parameter Real hover_w = 1050 "Draw assumed for the endurance estimate on the ground";

  input Real thrust_n = 0 "Total thrust from the flight controller";
  input Real moment_x = 0;
  input Real moment_y = 0;
  input Real moment_z = 0;
  input Real drag_power_w = 0;
  input Real flying = 0;

  LunCo.Electrical.Battery battery(voltage_nom=44.4, R_internal=0.06, capacity=8, ocv_span_fraction=0.2, soc_init=1)
    annotation(Placement(transformation(extent={{-92,-16},{-60,16}})));
  BusCapacitor bus annotation(Placement(transformation(extent={{-38,-72},{-2,-42}})));
  Avionics avionics annotation(Placement(transformation(extent={{-38,42},{-2,72}})));
  EscMotor front_left annotation(Placement(transformation(extent={{46,52},{86,86}})));
  EscMotor front_right annotation(Placement(transformation(extent={{46,10},{86,44}})));
  EscMotor rear_left annotation(Placement(transformation(extent={{46,-32},{86,2}})));
  EscMotor rear_right annotation(Placement(transformation(extent={{46,-74},{86,-40}})));

  output Real rpm_fl;
  output Real rpm_fr;
  output Real rpm_rl;
  output Real rpm_rr;
  output Real volts;
  output Real amps;
  output Real power_w;
  output Real battery_percent;
  output Real remaining_min;
  output Real low_battery;
  output Real land_now;
  output Real battery_dead;
equation
  connect(battery.p, bus.p) annotation(Line(points={{-60,0},{-20,0},{-20,-42}}, color={200,85,35}, thickness=0.75));
  connect(battery.p, avionics.p) annotation(Line(points={{-60,0},{-20,0},{-20,42}}, color={200,85,35}, thickness=0.75));
  connect(battery.p, front_left.p) annotation(Line(points={{-60,0},{22,0},{22,69},{46,69}}, color={200,85,35}, thickness=0.75));
  connect(battery.p, front_right.p) annotation(Line(points={{-60,0},{22,0},{22,27},{46,27}}, color={200,85,35}, thickness=0.75));
  connect(battery.p, rear_left.p) annotation(Line(points={{-60,0},{22,0},{22,-15},{46,-15}}, color={200,85,35}, thickness=0.75));
  connect(battery.p, rear_right.p) annotation(Line(points={{-60,0},{22,0},{22,-57},{46,-57}}, color={200,85,35}, thickness=0.75));

  // Rotor mixing: front is -z, right is +x. Diagonal pairs turn the same way.
  front_left.thrust_n = max(0, thrust_n / 4 + moment_x / (4 * arm) - moment_z / (4 * arm) + moment_y / (4 * yaw_arm));
  front_right.thrust_n = max(0, thrust_n / 4 + moment_x / (4 * arm) + moment_z / (4 * arm) - moment_y / (4 * yaw_arm));
  rear_left.thrust_n = max(0, thrust_n / 4 - moment_x / (4 * arm) - moment_z / (4 * arm) - moment_y / (4 * yaw_arm));
  rear_right.thrust_n = max(0, thrust_n / 4 - moment_x / (4 * arm) + moment_z / (4 * arm) + moment_y / (4 * yaw_arm));
  front_left.extra_w = drag_power_w / 4;
  front_right.extra_w = drag_power_w / 4;
  rear_left.extra_w = drag_power_w / 4;
  rear_right.extra_w = drag_power_w / 4;
  front_left.armed = flying;
  front_right.armed = flying;
  rear_left.armed = flying;
  rear_right.armed = flying;

  rpm_fl = front_left.rpm;
  rpm_fr = front_right.rpm;
  rpm_rl = rear_left.rpm;
  rpm_rr = rear_right.rpm;
  volts = battery.terminal_voltage_v;
  amps = battery.discharge_current_a;
  power_w = battery.discharge_power_w;
  battery_percent = battery.soc_percent;
  // Down to the 10 % reserve at the present draw, or at hover draw while on the ground
  remaining_min = max(0, battery.soc - 0.1) * capacity_wh * 60 / (if flying > 0.5 then max(200, power_w) else hover_w);
  low_battery = if battery.soc < 0.2 then 1 else 0;
  land_now = if battery.soc < 0.1 then 1 else 0;
  battery_dead = if battery.soc < 0.01 then 1 else 0;
  annotation(Diagram(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{38,-80},{94,93}}, radius=4, lineColor={185,90,30}),
    Text(extent={{40,94},{92,102}}, textString="Rotors", textColor={150,70,20}),
    Text(extent={{-96,-30},{-56,-21}}, textString="12S battery", textColor={30,40,60})}));
end DroneElectrical;
