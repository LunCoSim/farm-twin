model Quadcopter "Flight controller of a small field drone: velocity, yaw-rate and height commands in, rotor thrust and body moments out"
  parameter Real mass(unit="kg") = 10 "Airframe mass, matches physics:mass";
  parameter Real inertia_xz = 0.45 "Roll and pitch inertia, kg.m2";
  parameter Real inertia_y = 0.8 "Yaw inertia, kg.m2";
  parameter Real g = 9.81;
  parameter Real max_speed = 8 "Horizontal speed at full stick, m/s";
  parameter Real max_climb = 2.5 "m/s";
  parameter Real max_yaw_rate = 1.2 "rad/s";
  parameter Real max_altitude = 60 "Height ceiling over the flat field, m";
  parameter Real rest_height = 0.35 "Below this target height the rotors stop";
  parameter Real drag_area = 0.3 "Drag coefficient times frontal area, m2";
  parameter Real air_density = 1.2;
  parameter Real ki = 0.6 "Integral gain that holds position against a steady wind";
  parameter Real kv = 1.6, max_accel = 4, kp_alt = 3, kd_alt = 3.2, kp_att = 40, kd_att = 12, k_yaw = 6;

  // Pilot or program commands, -1..1 (climb and descend are 0..1)
  input Real forward_cmd = 0;
  input Real right_cmd = 0;
  input Real yaw_cmd = 0 "Positive turns left";
  input Real climb_cmd = 0;
  input Real descend_cmd = 0;
  // Body state from the physics engine, world frame
  input Real position_y = 0;
  input Real velocity_x = 0;
  input Real velocity_y = 0;
  input Real velocity_z = 0;
  input Real quat_w = 1;
  input Real quat_x = 0;
  input Real quat_y = 0;
  input Real quat_z = 0;
  input Real angvel_x = 0;
  input Real angvel_y = 0;
  input Real angvel_z = 0;
  // Wind at the field, from the sensor feed
  input Real wind_speed = 0 "m/s";
  input Real wind_from_deg = 0 "Direction the wind comes from: 0 north, 90 east";
  input Real wind_valid = 0 "1 while readings arrive; stale wind is not applied";
  input Real land_now = 0 "1 when the battery is nearly empty";
  input Real battery_dead = 0 "1 when the battery can no longer drive the motors";
  input Real position_hold = 0 "1 holds ground speed against the wind (GPS mode); 0 lets the wind carry the drone";
  parameter Real rotor_drag = 0.3 "Sideways drag of the spinning rotors per unit mass and airspeed, 1/s";

  output Real thrust_n "Total rotor thrust along body +Y";
  output Real moment_x;
  output Real moment_y;
  output Real moment_z;
  output Real target_height;
  output Real flying;
  output Real holding = position_hold;
  // Front camera gimbal, steered with I K (tilt) and J L (pan)
  input Real cam_pan_cmd = 0 "Positive turns left";
  input Real cam_tilt_cmd = 0 "Positive looks up";
  output Real cam_pan(start=0, fixed=true) "rad";
  output Real cam_tilt(start=-0.25, fixed=true) "rad";
  output Real drag_x "Aerodynamic force on airframe and rotors, world, N";
  output Real drag_z;
  output Real drag_power_w "Extra power spent pushing through the air";
  output Real air_speed;
  output Real ground_speed;
  output Real heading_deg "0 north, 90 east";
  output Real mode "0 landed, 1 hover, 2 moving, 3 climb, 4 descend, 5 auto-land";

  Real alt_target(start=0, fixed=true);
  Real iex(start=0, fixed=true), iez(start=0, fixed=true);
  Real up, down, ex, ez, air_x, air_z, rel_x, rel_z, axr, azr;
  Real fx, fz, rx, rz, ux, uy, uz, vdx, vdz, ax, ay, az, scale, dx, dy, dz, norm, on;
equation
  der(cam_pan) = if (cam_pan >= 2.6 and cam_pan_cmd > 0) or (cam_pan <= -2.6 and cam_pan_cmd < 0) then 0 else 1.2 * cam_pan_cmd;
  der(cam_tilt) = if (cam_tilt >= 0.5 and cam_tilt_cmd > 0) or (cam_tilt <= -1.55 and cam_tilt_cmd < 0) then 0 else 0.9 * cam_tilt_cmd;
  up = if land_now > 0.5 then 0 else min(1, max(0, climb_cmd));
  down = if land_now > 0.5 then 0.6 else min(1, max(0, descend_cmd));
  der(alt_target) = if (up > down and alt_target >= max_altitude) or (up < down and alt_target <= 0)
                    then 0 else (up - down) * max_climb;
  on = if alt_target > rest_height and battery_dead < 0.5 then 1 else 0;

  // Heading: body -Z (forward) and +X (right) seen from above
  fx = -2 * (quat_x * quat_z + quat_w * quat_y);
  fz = -(1 - 2 * (quat_x * quat_x + quat_y * quat_y));
  rx = 1 - 2 * (quat_y * quat_y + quat_z * quat_z);
  rz = 2 * (quat_x * quat_z - quat_w * quat_y);
  // Body +Y in the world
  ux = 2 * (quat_x * quat_y - quat_w * quat_z);
  uy = 1 - 2 * (quat_x * quat_x + quat_z * quat_z);
  uz = 2 * (quat_y * quat_z + quat_w * quat_x);

  vdx = max_speed * (forward_cmd * fx + right_cmd * rx);
  vdz = max_speed * (forward_cmd * fz + right_cmd * rz);
  // Air velocity in scene axes (+X east, -Z north) and the drag of the air moving past the drone
  air_x = if wind_valid > 0.5 then -wind_speed * sin(wind_from_deg * 3.14159265 / 180) else 0;
  air_z = if wind_valid > 0.5 then wind_speed * cos(wind_from_deg * 3.14159265 / 180) else 0;
  rel_x = air_x - velocity_x;
  rel_z = air_z - velocity_z;
  air_speed = sqrt(rel_x * rel_x + rel_z * rel_z);
  drag_x = (0.5 * air_density * drag_area * air_speed + on * mass * rotor_drag) * rel_x;
  drag_z = (0.5 * air_density * drag_area * air_speed + on * mass * rotor_drag) * rel_z;
  drag_power_w = on * 0.5 * air_density * drag_area * air_speed^3 / 0.7;

  // With position hold the velocity loop leans into the wind. Without it the sticks only tilt the drone.
  ex = vdx - velocity_x;
  ez = vdz - velocity_z;
  der(iex) = if on < 0.5 or position_hold < 0.5 then -5 * iex elseif abs(ex) > 2 or (iex > 6 and ex > 0) or (iex < -6 and ex < 0) then 0 else ex;
  der(iez) = if on < 0.5 or position_hold < 0.5 then -5 * iez elseif abs(ez) > 2 or (iez > 6 and ez > 0) or (iez < -6 and ez < 0) then 0 else ez;
  axr = if position_hold > 0.5 then kv * ex + ki * iex else max_accel * (forward_cmd * fx + right_cmd * rx);
  azr = if position_hold > 0.5 then kv * ez + ki * iez else max_accel * (forward_cmd * fz + right_cmd * rz);
  scale = min(1, max_accel / max(1e-3, sqrt(axr * axr + azr * azr)));
  ax = scale * axr;
  az = scale * azr;
  ay = max(-4, min(6, kp_alt * (alt_target - position_y) + kd_alt * ((up - down) * max_climb - velocity_y)));

  // Wanted thrust direction, then tilt the airframe toward it
  norm = sqrt(ax * ax + (g + ay) * (g + ay) + az * az);
  dx = ax / norm;
  dy = (g + ay) / norm;
  dz = az / norm;

  thrust_n = on * max(0, min(2 * mass * g, mass * (ax * ux + (g + ay) * uy + az * uz)));
  moment_x = on * inertia_xz * (kp_att * (uy * dz - uz * dy) - kd_att * angvel_x);
  moment_y = on * inertia_y * k_yaw * (yaw_cmd * max_yaw_rate - angvel_y);
  moment_z = on * inertia_xz * (kp_att * (ux * dy - uy * dx) - kd_att * angvel_z);
  target_height = alt_target;
  flying = on;
  ground_speed = sqrt(velocity_x * velocity_x + velocity_z * velocity_z);
  heading_deg = mod(atan2(fx, -fz) * 180 / 3.14159265 + 360, 360);
  mode = if on < 0.5 then 0 elseif land_now > 0.5 then 5 elseif up > down then 3 elseif down > up then 4
         elseif abs(forward_cmd) + abs(right_cmd) + abs(yaw_cmd) > 0.05 then 2 else 1;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={185,90,30}, fillColor={252,237,224}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Flight controller", textColor={185,90,30}),
    Text(extent={{-90,-40},{90,-14}}, textString="vehicle", textColor={95,105,125})}));
end Quadcopter;
