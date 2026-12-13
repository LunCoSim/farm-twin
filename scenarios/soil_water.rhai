// Daily FAO-56-style storage in millimeters. The caller supplies validated field
// retention limits and measured or modeled daily fluxes in the same units.
fn daily_balance(field_capacity, wilting_point, depth_mm, initial_vwc, days) {
    let storage = initial_vwc * depth_mm;
    let result = [];
    for day in days {
        let wet = storage + day.rain_mm - day.runoff_mm + day.net_irrigation_mm + day.capillary_rise_mm;
        let used = min(day.crop_et_mm, max(0.0, wet - wilting_point));
        let drainage = max(0.0, wet - used - field_capacity);
        storage = wet - used - drainage;
        result.push([day.date, storage, storage / depth_mm, max(0.0, storage - wilting_point),
            used, day.crop_et_mm - used, drainage]);
    }
    result
}
