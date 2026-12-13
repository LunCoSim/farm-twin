model FieldSensorSim "Stand-in field sensors, used while no USB sensor is plugged in"
  input Real clock_s(unit="s") = 43200 "Local time of day";
  input Real sunlight_wm2 = -1 "Sunlight from the weather service; -1 while unknown";

  // Parameters to calibrate against the real field.
  parameter Real field_capacity = 34 "Water the soil holds after draining, % by volume";
  parameter Real drain_tau(unit="s") = 7200 "How fast water moves down one layer";
  parameter Real evaporation(unit="1/s") = 2e-6 "Share of the top layer's water lost each second";
  parameter Real air_mean = 4 "Mean air temperature, degC";
  parameter Real air_swing = 4 "Half the day-night range, degC";
  parameter Real ec_per_moisture = 16 "Conductivity per % of water, uS/cm";
  parameter Real wind_mean = 3.0 "Mean wind, m/s";
  parameter Real wind_gust = 1.6 "Gust strength, m/s";
  parameter Real wind_tau(unit="s") = 2.0 "How fast the cups follow a gust";
  parameter Real rain_total = 0 "Rain counted by the gauge, mm";

  output Real moist1 = theta1 + 0.15 * sin(time / 7) "Top layer, % by volume";
  output Real moist2 = theta2 + 0.10 * sin(time / 11);
  output Real moist3 = theta3 + 0.05 * sin(time / 17);
  output Real temp1 = t1 + 0.05 * sin(time / 5);
  output Real temp2 = t2;
  output Real temp3 = t3;
  output Real ec1 = ec_per_moisture * moist1;
  output Real ec2 = ec_per_moisture * moist2;
  output Real ec3 = ec_per_moisture * moist3;
  output Real wind_speed = max(gust, 0.0);
  output Real lux = 110 * max(sun, 0.0);
  output Real rain_mm = rain_total;

  Real theta1(start=24, fixed=true);
  Real theta2(start=27, fixed=true);
  Real theta3(start=30, fixed=true);
  Real t1(start=4, fixed=true);
  Real t2(start=6, fixed=true);
  Real t3(start=7, fixed=true);
  Real gust(start=3, fixed=true);
protected
  constant Real pi = 3.14159265358979;
  Real air;
  Real sun;
equation
  air = air_mean - air_swing * cos(2 * pi * (clock_s - 14400) / 86400);
  // A winter day when the weather service has not answered: sun from 07:00 to 16:00.
  sun = if sunlight_wm2 >= 0 then sunlight_wm2 else 400 * sin(pi * (clock_s / 3600 - 7) / 9);
  der(theta1) = -evaporation * theta1 - (theta1 - theta2) / drain_tau;
  der(theta2) = (theta1 - theta2) / drain_tau - (theta2 - theta3) / drain_tau;
  der(theta3) = (theta2 - theta3) / drain_tau - max(theta3 - field_capacity, 0.0) / drain_tau;
  der(t1) = (air - t1) / 7200;
  der(t2) = (t1 - t2) / 21600;
  der(t3) = (t2 - t3) / 43200;
  der(gust) = (wind_mean + wind_gust * (0.7 * sin(time / 11) + 0.3 * sin(time / 3.7)) - gust) / wind_tau;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={0,125,115}, fillColor={224,244,241}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Simulated sensors", textColor={0,125,115}),
    Text(extent={{-90,-40},{90,-14}}, textString="sensor", textColor={95,105,125})}));
end FieldSensorSim;
