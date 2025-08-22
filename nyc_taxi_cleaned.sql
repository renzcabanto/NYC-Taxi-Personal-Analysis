-- Creating the total data for yellow, only choosing 2018,2019,2022 data 

With overall_data as (
Select concat(vendor_id,cast(format_date('%Y%m%d',DATE(pickup_datetime)) as INT64),
              cast(format_date('%Y%m%d',DATE(dropoff_datetime)) as INT64),pickup_location_id,dropoff_location_id) as event_key,
        pickup_datetime,
        dropoff_datetime,
        extract (hour from pickup_datetime) as hour_of_travel,
        date_diff(dropoff_datetime,pickup_datetime,minute) as trip_duration_minutes,
        passenger_count,
        fare_amount,
        pickup_location_id,
        dropoff_location_id

FROM bigquery-public-data.new_york_taxi_trips.tlc_yellow_trips_2022 

where 
date_diff(dropoff_datetime,pickup_datetime,minute) > 0 
and fare_amount is not null 
and pickup_location_id <> dropoff_location_id
and pickup_location_id is not null
and dropoff_location_id is not null 
), centroids as (
Select zone_id, 
        borough,
        zone_name,
        zone_geom,
         ST_CENTROID(zone_geom) AS zone_centroid,
            ST_Y(ST_CENTROID(zone_geom)) AS latitude,
            ST_X(ST_CENTROID(zone_geom)) AS longitude    
from bigquery-public-data.new_york_taxi_trips.taxi_zone_geom 

), fare_offset_hour as ( 

Select pickup_location_id,
        dropoff_location_id, 
        hour_of_travel,
        -- avg(fare_amount) OVER (PARTITION BY pickup_location_id,dropoff_location_id) as normalized_fare, 
        avg(fare_amount) as current_hour_fare 

from overall_data
where fare_amount > 0  

group by 1,2,3
), fare_general_average as (

Select pickup_location_id,
        dropoff_location_id, 
        avg(fare_amount) as avg_fare
from overall_data 
where fare_amount > 0 

group by 1,2
), fare_comparison  as (
Select foh.pickup_location_id,
        foh.dropoff_location_id, 
        foh.hour_of_travel, 
        avg_fare,
        case when foh.current_hour_fare > 1.2*fga.avg_fare then 1 else 0 end as surge_flag

      from fare_offset_hour as foh
            left join fare_general_average as fga
                  on  foh.pickup_location_id = fga.pickup_location_id
                        and  foh.dropoff_location_id =  fga.dropoff_location_id
)



Select od.*,
            pu.borough as pu_borough,
            pu.zone_name as pu_zone_name,
            pu.zone_geom as pu_zone_geom,
            pu.zone_centroid as pu_zone_centroid,
            pu.latitude as pu_lat,
            pu.longitude as pu_long,
            dp.borough as dp_borough,
            dp.zone_name as dp_zone_name,
            dp.zone_geom as dp_zone_geom,
            dp.zone_centroid as dp_zone_centroid,
            dp.latitude as dp_lat,
            dp.longitude as dp_long,
			fc.surge_flag,
            case when fc.surge_flag = 1 then od.fare_amount - fc.avg_fare end as surge_cost 


from overall_data as od
      left join centroids as pu
            on od.pickup_location_id = pu.zone_id
      left join centroids as dp
            on od.dropoff_location_id = dp.zone_id 
      left join fare_comparison as fc 
                  on  od.pickup_location_id = fc.pickup_location_id
                        and  od.dropoff_location_id =  fc.dropoff_location_id
                          and od.hour_of_travel = fc.hour_of_travel


