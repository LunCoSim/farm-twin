model WindFeed "Wind at the field: the anemometer, or the weather service while none is reading"
  parameter Real period(unit="s") = 0.05 "Step at which new readings are picked up";
  parameter Real stale_after(unit="s") = 2.0 "Silence after which the feed is reported stale";
  input Real speed_ms = 0 "Wind speed of the last reading";
  input Real frame_time_s(unit="s") = 0 "UTC of the last reading, Unix seconds; a new value is a new reading";
  input Real speed_on = 1 "Dashboard switch: 0 hides the speed and stops it acting on anything";
  input Real direction_on = 1 "Dashboard switch: 0 hides the direction";
  input Real feed_mode = 0 "0 unavailable, 1 simulated, 2 live bench, 3 weather service, 4 field";
  input Real weather_hhmm = -1 "Local time of the last weather service value as hhmm; -1 before the first";
  input Real weather_synced_hhmm = -1 "Local time the weather service was last fetched, as hhmm";
  input Real weather_stamp = -1 "Date and time of the last sync as mmddhhmm, kept between runs; -1 if never";
  input Real weather_failed = 0 "1 while the weather service cannot be reached";
  input Real direction_mean_deg = 0 "Weather service direction, degrees the wind comes from; 0 when unknown";
  parameter Real default_direction_deg = 135 "South-east, the Kosava of Vojvodina";
  output Real wind_from_deg = if direction_mean_deg > 0 then direction_mean_deg
    else mod(default_direction_deg + 18 * sin(time / 23) + 7 * sin(time / 5.1), 360)
    "No direction sensor is fitted: the weather service's, and simulated until it answers";
  output Real data_hhmm = weather_hhmm;
  output Real synced_hhmm = weather_synced_hhmm;
  output Real fetch_failed = weather_failed;
  output Real synced_stamp = weather_stamp;
  output Real wind_speed = if speed_on > 0.5 then speed else 0 "Last accepted speed, m/s";
  output Real valid = if speed_on > 0.5 then current else 0 "1 while speed readings keep arriving";
  output Real push_valid = if speed_on > 0.5 and direction_on > 0.5 then current else 0
    "1 while both speed and direction can act on a vehicle";
  output Real speed_enabled = speed_on;
  output Real direction_enabled = direction_on;
  output Real source_time_s = stamp;
  output Real mode = feed_mode;
  output Real peak_speed = peak "Highest accepted speed since the Twin opened";
  discrete Real speed(start=0, fixed=true);
  discrete Real peak(start=0, fixed=true);
  discrete Real current(start=0, fixed=true);
  discrete Real stamp(start=0, fixed=true);
  discrete Real quiet(unit="s", start=0, fixed=true);
protected
  Real arrived "1 when a new reading is present this step";
equation
  arrived = if frame_time_s > 0 and abs(frame_time_s - pre(stamp)) > 1e-3 then 1 else 0;
algorithm
  when sample(0.05, period) then
    quiet := if arrived > 0.5 then 0 else pre(quiet) + period;
    speed := if arrived > 0.5 and speed_ms >= 0 then speed_ms else pre(speed);
    current := if arrived > 0.5 then (if speed_ms >= 0 then 1 else 0)
      elseif quiet >= stale_after - 1e-6 then 0 else pre(current);
    peak := max(pre(peak), speed);
    stamp := if arrived > 0.5 then frame_time_s else pre(stamp);
  end when;
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={0,125,115}, fillColor={224,244,241}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Wind", textColor={0,125,115}),
    Text(extent={{-90,-40},{90,-14}}, textString="sensor", textColor={95,105,125})}));
end WindFeed;
