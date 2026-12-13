model TractorControls "Steering column and accelerator of the tractor: the stick asks, the machine follows at its own pace"
  parameter Real steer_rate(unit="1/s") = 0.9 "Full lock from straight ahead takes about 1.1 s";
  parameter Real throttle_rate(unit="1/s") = 0.8 "Accelerator from idle to full takes about 1.3 s";
  parameter Real release_rate(unit="1/s") = 2.5 "Letting go of the accelerator is quicker";
  parameter Real settle(unit="s") = 0.05 "Smooths the last part of each movement";

  input Real steer = 0 "Asked steering, -1..1, positive right";
  input Real throttle = 0 "Asked drive, -1..1";

  output Real wheel(start=0, fixed=true) "Steering actually applied, -1..1";
  output Real pedal(start=0, fixed=true) "Drive actually applied, -1..1";
protected
  Real asked_wheel, asked_pedal, pedal_limit;
equation
  asked_wheel = max(-1, min(1, steer));
  asked_pedal = max(-1, min(1, throttle));
  der(wheel) = max(-steer_rate, min(steer_rate, (asked_wheel - wheel) / settle));
  pedal_limit = if abs(asked_pedal) < abs(pedal) then release_rate else throttle_rate;
  der(pedal) = max(-pedal_limit, min(pedal_limit, (asked_pedal - pedal) / settle));
  annotation(Icon(coordinateSystem(extent={{-100,-100},{100,100}}), graphics={
    Rectangle(extent={{-100,-70},{100,70}}, radius=14, lineColor={185,90,30}, fillColor={252,237,224}, fillPattern=FillPattern.Solid),
    Text(extent={{-90,6},{90,40}}, textString="Tractor controls", textColor={185,90,30}),
    Text(extent={{-90,-40},{90,-14}}, textString="vehicle", textColor={95,105,125})}));
end TractorControls;
