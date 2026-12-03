package service

import (
	"context"
	"encoding/json"
	"errors"
	"strings"
	"testing"
	"time"

	"github.com/sarthi/server/internal/domain"
)

// HUMAN REVIEW REQUIRED: fare maths. Pay as you go (docs/features/
// pay-as-you-go.md): ₹60 covers the first 15 minutes, then ₹2 a minute (₹3
// in a luxury car), plus the night charge. No hours are booked.

// payAsYouGoDetails is a pay-as-you-go payload as the customer app sends it,
// quoting the rate for carType.
func payAsYouGoDetails(carType string) map[string]any {
	perMinute := 200.0
	if carType == string(domain.CarTypeLuxury) {
		perMinute = 300.0
	}
	return map[string]any{
		"pickup":      place("India Gate, New Delhi", 28.611, 77.2345),
		"scheduledAt": "2026-10-24T13:30:00.000",
		"car": map[string]any{
			"registration": "DL01AB1234", "carType": carType, "transmission": "automatic",
		},
		"minFarePaise":    6000.0,
		"includedMinutes": 15.0,
		"perMinutePaise":  perMinute,
	}
}

// meteredPlan is the plan of a pay-as-you-go trip in a carType car, booked
// for at.
func meteredPlan(t *testing.T, carType string, at time.Time) tripPlan {
	t.Helper()
	p, err := parseTripPlan(TripPayAsYouGo, payAsYouGoDetails(carType))
	if err != nil {
		t.Fatalf("parseTripPlan: %v", err)
	}
	p.ScheduledAt = at
	return p
}

func TestParseTripPlan_payAsYouGo(t *testing.T) {
	p, err := parseTripPlan(TripPayAsYouGo, payAsYouGoDetails("sedan"))
	if err != nil {
		t.Fatalf("parseTripPlan: %v", err)
	}
	if p.Pickup.Address != "India Gate, New Delhi" || p.Car == nil || p.Car.Registration != "DL01AB1234" {
		t.Errorf("pickup %+v car %+v", p.Pickup, p.Car)
	}
	if want := time.Date(2026, 10, 24, 8, 0, 0, 0, time.UTC); !p.ScheduledAt.Equal(want) {
		t.Errorf("scheduledAt = %v, want %v", p.ScheduledAt, want)
	}
	if p.Hours != 0 || p.QuotedFarePaise != 0 {
		t.Errorf("hours %d quoted %d, want none", p.Hours, p.QuotedFarePaise)
	}
	if p.Meter == nil || *p.Meter != (meterRate{MinFarePaise: 6000, IncludedMinutes: 15, PerMinutePaise: 200}) {
		t.Fatalf("meter = %+v, want ₹60 / 15 min / ₹2", p.Meter)
	}
	// Before the trip ends the fare is the minimum, an estimate; the driver
	// is held for the planning block.
	if fare, estimated := p.Fare(); fare != 6000 || !estimated {
		t.Errorf("Fare() = %d (estimated %v), want 6000 estimated", fare, estimated)
	}
	if p.Duration() != payAsYouGoBlock || payAsYouGoBlock != 2*time.Hour {
		t.Errorf("Duration() = %v, want the 2 h block", p.Duration())
	}

	// A stored booking keeps the rate it was booked at.
	old := payAsYouGoDetails("sedan")
	old["perMinutePaise"] = 150.0
	if p, err := parseTripPlan(TripPayAsYouGo, old); err != nil || p.Meter.PerMinutePaise != 150 {
		t.Errorf("older rate: per minute = %+v, %v; want 150", p.Meter, err)
	}

	// No rate sent: the server's, for the car.
	for carType, want := range map[string]int64{"sedan": 200, "luxury": 300} {
		bare := payAsYouGoDetails(carType)
		delete(bare, "minFarePaise")
		delete(bare, "includedMinutes")
		delete(bare, "perMinutePaise")
		p, err := parseTripPlan(TripPayAsYouGo, bare)
		if err != nil || p.Meter == nil || *p.Meter != (meterRate{MinFarePaise: 6000, IncludedMinutes: 15, PerMinutePaise: want}) {
			t.Errorf("%s without a rate: meter = %+v, %v", carType, p.Meter, err)
		}
	}

	// Unreadable: no pickup, or a rate that isn't whole paise.
	noPickup := payAsYouGoDetails("sedan")
	delete(noPickup, "pickup")
	if _, err := parseTripPlan(TripPayAsYouGo, noPickup); !errors.Is(err, errBadTrip) {
		t.Errorf("no pickup: err = %v, want errBadTrip", err)
	}
	fraction := payAsYouGoDetails("sedan")
	fraction["perMinutePaise"] = 200.5
	if _, err := parseTripPlan(TripPayAsYouGo, fraction); !errors.Is(err, errBadTrip) {
		t.Errorf("fractional rate: err = %v, want errBadTrip", err)
	}
}

func TestCheckBookable_payAsYouGoRate(t *testing.T) {
	for _, tc := range []struct {
		name    string
		carType string
		change  func(d map[string]any)
		want    error
	}{
		{"the server's rate", "sedan", func(map[string]any) {}, nil},
		{"luxury at ₹3 a minute", "luxury", func(map[string]any) {}, nil},
		{"no rate sent", "sedan", func(d map[string]any) {
			delete(d, "minFarePaise")
			delete(d, "includedMinutes")
			delete(d, "perMinutePaise")
		}, nil},
		{"cheaper per minute", "sedan", func(d map[string]any) { d["perMinutePaise"] = 100.0 }, ErrFareMismatch},
		{"lower minimum", "sedan", func(d map[string]any) { d["minFarePaise"] = 3000.0 }, ErrFareMismatch},
		{"more minutes included", "sedan", func(d map[string]any) { d["includedMinutes"] = 30.0 }, ErrFareMismatch},
		{"luxury at the standard rate", "luxury", func(d map[string]any) { d["perMinutePaise"] = 200.0 }, ErrFareMismatch},
		{"only part of the rate", "sedan", func(d map[string]any) { delete(d, "minFarePaise") }, ErrFareMismatch},
	} {
		d := payAsYouGoDetails(tc.carType)
		tc.change(d)
		p, err := parseTripPlan(TripPayAsYouGo, d)
		if err != nil {
			t.Errorf("%s: parse: %v", tc.name, err)
			continue
		}
		if err := p.checkBookable(TripPayAsYouGo); !errors.Is(err, tc.want) {
			t.Errorf("%s: checkBookable = %v, want %v", tc.name, err, tc.want)
		}
	}
}

func TestMeteredFare(t *testing.T) {
	day := time.Date(2026, 10, 24, 10, 0, 0, 0, ist)
	at := func(hour, minute int) time.Time { return time.Date(2026, 10, 24, hour, minute, 0, 0, ist) }
	for _, tc := range []struct {
		name    string
		carType string
		booked  time.Time
		started time.Time
		used    time.Duration
		minutes int
		time    int64
		night   int64
		total   int64
	}{
		{"ended at once", "sedan", day, day, 0, 0, 0, 0, 6000},
		{"inside the first 15 minutes", "sedan", day, day, 9 * time.Minute, 9, 0, 0, 6000},
		{"exactly 15 minutes", "sedan", day, day, 15 * time.Minute, 15, 0, 0, 6000},
		{"the 16th minute", "sedan", day, day, 16 * time.Minute, 16, 200, 0, 6200},
		{"seconds are dropped", "sedan", day, day, 47*time.Minute + 50*time.Second, 47, 6400, 0, 12400},
		{"an hour", "sedan", day, day, time.Hour, 60, 9000, 0, 15000},
		{"an hour in a luxury car", "luxury", day, day, time.Hour, 60, 13500, 0, 19500},
		{"four hours", "sedan", day, day, 4 * time.Hour, 240, 45000, 0, 51000},
		{"clock skew counts as no time", "sedan", day, day, -time.Minute, 0, 0, 0, 6000},
		// 23:00–23:47: all of it at night, one part hour — ₹50 + ₹24.
		{"started at night", "sedan", at(23, 0), at(23, 0), 47 * time.Minute, 47, 6400, 7400, 19800},
		// 21:30–21:50 never reaches 22:00.
		{"ended before 22:00", "sedan", at(21, 30), at(21, 30), 20 * time.Minute, 20, 1000, 0, 7000},
		// 21:30–22:17: 17 night minutes, one part hour.
		{"ran into the night", "sedan", at(21, 30), at(21, 30), 47 * time.Minute, 47, 6400, 7400, 19800},
		// 21:00–23:30: 90 night minutes, two part hours — ₹50 + 2 × ₹24.
		{"two night hours", "sedan", at(21, 0), at(21, 0), 150 * time.Minute, 150, 27000, 9800, 42800},
		// Booked 23:30, started 00:05 the next day: still the booked night.
		{"night follows the booked day", "sedan", at(23, 30), at(23, 30).Add(35 * time.Minute), 20 * time.Minute, 20, 1000, 7400, 14400},
		// 30 h is billed as 24: ₹60 + 1,425 × ₹2, and 22:00–10:00 is 12
		// night hours — ₹50 + 12 × ₹24.
		{"capped at a day", "sedan", day, day, 30 * time.Hour, 1440, 285000, 33800, 324800},
	} {
		p := meteredPlan(t, tc.carType, tc.booked)
		got := meteredFare(p, tc.started, tc.started.Add(tc.used))
		if got.Minutes != tc.minutes || got.MinFarePaise != 6000 || got.TimePaise != tc.time ||
			got.NightPaise != tc.night || got.total() != tc.total {
			t.Errorf("%s: got %+v (total %d), want minutes %d time %d night %d total %d",
				tc.name, got, got.total(), tc.minutes, tc.time, tc.night, tc.total)
		}
	}
}

// The meter doesn't care who ended the trip, and the ₹60 it was booked at
// neither caps the fare nor is added to it.
func TestFinalFare_payAsYouGo(t *testing.T) {
	day := time.Date(2026, 10, 24, 10, 0, 0, 0, ist)
	p := meteredPlan(t, "sedan", day)
	const customer, driver = true, false
	for _, tc := range []struct {
		used time.Duration
		want int64
	}{
		{10 * time.Minute, 6000},
		{47 * time.Minute, 12400},
		{5 * time.Hour, 63000}, // not the hourly tariff's ₹540
	} {
		for _, by := range []bool{customer, driver} {
			if got := finalFare(p, 6000, day, day.Add(tc.used), by); got != tc.want {
				t.Errorf("%v (by customer %v): got %d, want %d", tc.used, by, got, tc.want)
			}
		}
	}
}

func TestRecord_payAsYouGo(t *testing.T) {
	ctx := context.Background()
	store := &fakeBookingStore{}
	svc := newTestBookingService(store)
	if _, _, err := svc.Record(ctx, "u1", TripPayAsYouGo, payAsYouGoDetails("sedan"), "", false); err != nil {
		t.Fatalf("Record: %v", err)
	}
	if store.params.TripType != TripPayAsYouGo || store.params.FarePaise != 6000 || !store.params.FareEstimated {
		t.Errorf("stored %q fare %d (estimated %v), want payAsYouGo 6000 estimated",
			store.params.TripType, store.params.FarePaise, store.params.FareEstimated)
	}
	if want := time.Date(2026, 10, 24, 8, 0, 0, 0, time.UTC); !store.params.ScheduledAt.Equal(want) {
		t.Errorf("scheduledAt = %v, want %v", store.params.ScheduledAt, want)
	}

	// The rate depends on the car: one is needed whatever the app build.
	noCar := payAsYouGoDetails("sedan")
	delete(noCar, "car")
	store = &fakeBookingStore{}
	if _, _, err := newTestBookingService(store).Record(ctx, "u1", TripPayAsYouGo, noCar, "", false); !errors.Is(err, ErrCarRequired) || store.insertHit {
		t.Errorf("no car: err = %v (stored %v), want ErrCarRequired and nothing stored", err, store.insertHit)
	}

	cheap := payAsYouGoDetails("sedan")
	cheap["perMinutePaise"] = 100.0
	store = &fakeBookingStore{}
	if _, _, err := newTestBookingService(store).Record(ctx, "u1", TripPayAsYouGo, cheap, "", true); !errors.Is(err, ErrFareMismatch) || store.insertHit {
		t.Errorf("tampered rate: err = %v (stored %v), want ErrFareMismatch and nothing stored", err, store.insertHit)
	}

	// 20 minutes before the start: too soon, like any booking.
	store = &fakeBookingStore{}
	soon := newTestBookingService(store)
	soon.now = func() time.Time { return time.Date(2026, 10, 24, 7, 40, 0, 0, time.UTC) }
	if _, _, err := soon.Record(ctx, "u1", TripPayAsYouGo, payAsYouGoDetails("sedan"), "", true); !errors.Is(err, ErrBookingTooSoon) || store.insertHit {
		t.Errorf("too soon: err = %v (stored %v), want ErrBookingTooSoon", err, store.insertHit)
	}
}

// meteredCustomerRide is u1's pay-as-you-go booking in status, with d1
// driving, started at started (nil for not yet).
func meteredCustomerRide(id string, status domain.RideStatus, started *time.Time) domain.UserBooking {
	ub := customerRide(id, status, "d1")
	ub.Booking.TripType, ub.Booking.Details = TripPayAsYouGo, payAsYouGoDetails("sedan")
	ub.Booking.FarePaise, ub.Booking.FareEstimated = 6000, true
	ub.Booking.StartedAt = started
	return ub
}

func TestEndEarly_payAsYouGo(t *testing.T) {
	ctx := context.Background()
	started := time.Date(2026, 10, 24, 8, 0, 0, 0, time.UTC) // 13:30 IST
	store := &fakeBookingStore{listed: []domain.UserBooking{
		meteredCustomerRide("meter", domain.RideStatusInProgress, &started),
	}}
	svc := newTestBookingService(store)
	alerts := &cancelAlerts{}
	svc.alerts = alerts
	svc.now = func() time.Time { return started.Add(47*time.Minute + 50*time.Second) }

	got, err := svc.EndEarly(ctx, "u1", "meter")
	if err != nil {
		t.Fatalf("EndEarly: %v", err)
	}
	// ₹60 + 32 × ₹2.
	if got.Status != domain.RideStatusCompleted || got.FarePaise != 12400 || got.PaymentStatus != domain.RidePaymentDue {
		t.Errorf("ended trip = status %q fare %d payment %q; want completed, 12400, due",
			got.Status, got.FarePaise, got.PaymentStatus)
	}
	// Nothing was "booked" to compare against, and the fare is final.
	if got.BookedFarePaise != 0 || got.FareEstimated {
		t.Errorf("booked fare %d, estimated %v; want none, final", got.BookedFarePaise, got.FareEstimated)
	}
	if store.listed[0].Booking.FarePaise != 12400 {
		t.Errorf("store got fare %d, want 12400", store.listed[0].Booking.FarePaise)
	}
	if len(alerts.ended) != 1 || alerts.ended[0].FarePaise != 12400 {
		t.Errorf("driver alerts = %+v, want one at 12400", alerts.ended)
	}
}

func TestComplete_payAsYouGo(t *testing.T) {
	started := testNow.Add(-47*time.Minute - 50*time.Second)
	rb := meteredDriverRide("meter", testNow.Add(-time.Hour))
	rb.Booking.Status, rb.Booking.DriverID, rb.Booking.StartedAt = domain.RideStatusInProgress, "both", &started
	store := newFakeRideStore(rb)
	svc := newRideService(store)

	ride, err := svc.Complete(context.Background(), "both", "meter")
	if err != nil {
		t.Fatalf("Complete: %v", err)
	}
	if ride.Status != domain.RideStatusCompleted || ride.FarePaise != 12400 {
		t.Errorf("ride = status %q fare %d, want completed at 12400", ride.Status, ride.FarePaise)
	}
	if got := store.rides["meter"].Booking.FarePaise; got != 12400 {
		t.Errorf("store got fare %d, want 12400", got)
	}
	if ride.BookedFarePaise != 0 || ride.FareEstimated {
		t.Errorf("booked fare %d, estimated %v; want none, final", ride.BookedFarePaise, ride.FareEstimated)
	}
}

// meteredDriverRide is an open pay-as-you-go request at India Gate starting
// at start, in an automatic sedan.
func meteredDriverRide(id string, start time.Time) domain.RideBooking {
	rb := openRide(id, start, 1, "automatic")
	d := payAsYouGoDetails("sedan")
	d["scheduledAt"] = start.Format(time.RFC3339)
	rb.Booking.TripType, rb.Booking.Details = TripPayAsYouGo, d
	rb.Booking.FarePaise, rb.Booking.FareEstimated = 6000, true
	return rb
}

// jsonKeys is v's top-level JSON object.
func jsonKeys(t *testing.T, v any) map[string]any {
	t.Helper()
	raw, err := json.Marshal(v)
	if err != nil {
		t.Fatal(err)
	}
	var out map[string]any
	if err := json.Unmarshal(raw, &out); err != nil {
		t.Fatal(err)
	}
	return out
}

func TestCustomerBooking_payAsYouGoMeter(t *testing.T) {
	ctx := context.Background()
	now := time.Date(2026, 10, 24, 6, 0, 0, 0, time.UTC)

	open := meteredCustomerRide("open", domain.RideStatusAccepted, nil)
	cb, ok := toCustomerBooking(ctx, open, now, 0)
	if !ok {
		t.Fatal("unreadable")
	}
	if cb.TripType != TripPayAsYouGo || cb.FarePaise != 6000 || !cb.FareEstimated || cb.Hours != 0 || cb.FareBreakdown != nil {
		t.Errorf("open booking = %+v", cb)
	}
	if cb.Meter == nil || cb.Meter.MinFarePaise != 6000 || cb.Meter.IncludedMinutes != 15 || cb.Meter.PerMinutePaise != 200 ||
		cb.Meter.Minutes != nil || cb.Meter.TimePaise != nil || cb.Meter.NightPaise != nil {
		t.Errorf("open meter = %+v, want the rate and no parts", cb.Meter)
	}
	if !cb.EndsAt.Equal(cb.ScheduledAt.Add(2 * time.Hour)) {
		t.Errorf("endsAt = %v, want start + 2 h", cb.EndsAt)
	}
	keys := jsonKeys(t, cb)
	meter, _ := keys["meter"].(map[string]any)
	if meter["minFarePaise"] != 6000.0 || meter["includedMinutes"] != 15.0 || meter["perMinutePaise"] != 200.0 || len(meter) != 3 {
		t.Errorf("meter JSON = %v", keys["meter"])
	}
	for _, key := range []string{"hours", "fareBreakdown", "bookedFarePaise"} {
		if _, has := keys[key]; has {
			t.Errorf("JSON has %q, want it left out", key)
		}
	}

	// Completed after 47 minutes: the parts add up to the fare, which is
	// final, and there is no "booked" fare to compare with.
	started := time.Date(2026, 10, 24, 8, 0, 0, 0, time.UTC)
	ended := started.Add(47*time.Minute + 50*time.Second)
	done := meteredCustomerRide("done", domain.RideStatusCompleted, &started)
	done.Booking.CompletedAt, done.Booking.FarePaise, done.Booking.BookedFarePaise = &ended, 12400, 6000
	cb, _ = toCustomerBooking(ctx, done, ended, 0)
	if cb.FarePaise != 12400 || cb.FareEstimated || cb.BookedFarePaise != 0 || cb.PaymentStatus != domain.RidePaymentDue {
		t.Errorf("completed booking = fare %d estimated %v booked %d payment %q",
			cb.FarePaise, cb.FareEstimated, cb.BookedFarePaise, cb.PaymentStatus)
	}
	m := cb.Meter
	if m == nil || m.Minutes == nil || *m.Minutes != 47 || m.TimePaise == nil || *m.TimePaise != 6400 ||
		m.NightPaise == nil || *m.NightPaise != 0 || m.MinFarePaise+*m.TimePaise+*m.NightPaise != cb.FarePaise {
		t.Errorf("completed meter = %+v", m)
	}
	doneMeter, _ := jsonKeys(t, cb)["meter"].(map[string]any)
	if doneMeter["minutes"] != 47.0 || doneMeter["timePaise"] != 6400.0 || doneMeter["nightPaise"] != 0.0 {
		t.Errorf("completed meter JSON = %v, want minutes, timePaise and a zero nightPaise", doneMeter)
	}

	// A fare the meter doesn't explain (set by hand): the rate, no parts,
	// rather than lines that don't add up.
	done.Booking.FarePaise = 10000
	cb, _ = toCustomerBooking(ctx, done, ended, 0)
	if cb.FarePaise != 10000 || cb.Meter == nil || cb.Meter.Minutes != nil || cb.Meter.TimePaise != nil {
		t.Errorf("hand-set fare: fare %d meter %+v, want no parts", cb.FarePaise, cb.Meter)
	}

	// Other trip types carry no meter.
	if cb, _ := toCustomerBooking(ctx, customerRide("rt", domain.RideStatusAccepted, "d1"), now, 0); cb.Meter != nil {
		t.Errorf("round trip meter = %+v, want none", cb.Meter)
	}
}

func TestDriverRide_payAsYouGoMeter(t *testing.T) {
	start := testNow.Add(3 * time.Hour)
	open := meteredDriverRide("open", start)

	// The open request, as drivers see it before accepting, names the rate.
	ride, plan, ok := toDriverRide(open, false)
	if !ok || plan.Meter == nil {
		t.Fatalf("unreadable: ok %v plan %+v", ok, plan)
	}
	if ride.TripType != TripPayAsYouGo || ride.FarePaise != 6000 || !ride.FareEstimated || ride.Hours != 0 {
		t.Errorf("open ride = %+v", ride)
	}
	if ride.Meter == nil || ride.Meter.MinFarePaise != 6000 || ride.Meter.IncludedMinutes != 15 ||
		ride.Meter.PerMinutePaise != 200 || ride.Meter.Minutes != nil {
		t.Errorf("open meter = %+v, want the rate and no parts", ride.Meter)
	}
	if !ride.EndsAt.Equal(start.Add(2 * time.Hour)) {
		t.Errorf("endsAt = %v, want start + 2 h", ride.EndsAt)
	}

	// Completed after 47 minutes that ran into the night (21:30–22:17 IST).
	started := time.Date(2026, 10, 25, 21, 30, 0, 0, ist)
	ended := started.Add(47 * time.Minute)
	done := meteredDriverRide("done", started)
	done.Booking.Status, done.Booking.DriverID = domain.RideStatusCompleted, "both"
	done.Booking.StartedAt, done.Booking.CompletedAt = &started, &ended
	done.Booking.FarePaise, done.Booking.BookedFarePaise = 19800, 6000
	ride, _, _ = toDriverRide(done, true)
	if ride.FarePaise != 19800 || ride.FareEstimated || ride.BookedFarePaise != 0 {
		t.Errorf("completed ride = fare %d estimated %v booked %d", ride.FarePaise, ride.FareEstimated, ride.BookedFarePaise)
	}
	m := ride.Meter
	if m == nil || m.Minutes == nil || *m.Minutes != 47 || *m.TimePaise != 6400 || *m.NightPaise != 7400 {
		t.Errorf("completed meter = %+v, want 47 min, 6400, night 7400", m)
	}
	if _, has := jsonKeys(t, ride)["bookedFarePaise"]; has {
		t.Error("JSON has bookedFarePaise, want it left out")
	}

	// Other trip types carry no meter.
	if ride, _, _ := toDriverRide(openRide("rt", start, 2, "automatic"), false); ride.Meter != nil {
		t.Errorf("round trip meter = %+v, want none", ride.Meter)
	}
}

// A pay-as-you-go ride has no end, so it holds its driver for the 2 h block
// (plus the usual gap between rides).
func TestOverlaps_payAsYouGoHoldsTwoHours(t *testing.T) {
	start := time.Date(2026, 10, 24, 10, 0, 0, 0, ist)
	meter := meteredPlan(t, "sedan", start)
	next := func(after time.Duration) tripPlan { return tripPlan{ScheduledAt: start.Add(after), Hours: 1} }
	if !overlaps(meter, next(2*time.Hour+15*time.Minute)) {
		t.Error("a ride 2 h 15 min later doesn't clash, want a clash")
	}
	if overlaps(meter, next(2*time.Hour+30*time.Minute)) {
		t.Error("a ride 2 h 30 min later clashes, want it free")
	}
}

func TestRideRequestPush_payAsYouGo(t *testing.T) {
	svc, tokens, sender, tr := newNotifyTest(t)
	svc.fallbackBelow = 0
	placeDriver(t, tr, "both", gateLat, gateLng+0.005, testNow.Add(-time.Minute))
	_ = tokens.SaveForDriver(context.Background(), "both", "tok-both")

	rb := meteredDriverRide("ride-1", testNow.Add(3*time.Hour))
	plan, err := planOf(rb.Booking)
	if err != nil {
		t.Fatal(err)
	}
	svc.RideRequested(context.Background(), rb.Booking, plan)
	svc.Wait()

	m, ok := sender.byToken()["tok-both"]
	if !ok {
		t.Fatalf("no push sent: %+v", sender.sent)
	}
	if m.Title != "New ride request · from ₹60" {
		t.Errorf("title = %q", m.Title)
	}
	if !containsAll(m.Body, "12:00 PM", "Pay as you go, ₹2/min after 15 min") {
		t.Errorf("body = %q", m.Body)
	}
}

func TestRideEndedEarlyPush_payAsYouGo(t *testing.T) {
	svc, tokens, sender, _ := newNotifyTest(t)
	_ = tokens.SaveForDriver(context.Background(), "both", "tok-both")
	started := testNow.Add(-47*time.Minute - 50*time.Second)
	ended := testNow
	rb := meteredDriverRide("ride-1", testNow.Add(-time.Hour))
	rb.Booking.DriverID, rb.Booking.Status = "both", domain.RideStatusCompleted
	rb.Booking.StartedAt, rb.Booking.CompletedAt = &started, &ended
	rb.Booking.FarePaise, rb.Booking.BookedFarePaise = 12400, 6000
	plan, _ := planOf(rb.Booking)

	svc.RideEndedEarly(context.Background(), rb.Booking, plan)
	svc.Wait()

	if m := sender.byToken()["tok-both"]; m.Body != "The customer ended the trip. They pay ₹124 for 47 min." {
		t.Errorf("body = %q", m.Body)
	}
}

// The back office shows the minimum as an estimate, and the metered fare as
// final.
func TestAdminBooking_payAsYouGoFareIsFinalOnceCompleted(t *testing.T) {
	row := domain.AdminBookingRow{Booking: meteredDriverRide("m", testNow).Booking}
	if ab := toAdminBooking(row, testNow); !ab.FareEstimated || ab.FarePaise != 6000 {
		t.Errorf("open: fare %d estimated %v, want 6000 estimated", ab.FarePaise, ab.FareEstimated)
	}
	row.Booking.Status, row.Booking.FarePaise, row.Booking.BookedFarePaise = domain.RideStatusCompleted, 12400, 6000
	if ab := toAdminBooking(row, testNow); ab.FareEstimated || ab.FarePaise != 12400 || ab.BookedFarePaise != 0 {
		t.Errorf("completed: fare %d estimated %v booked %d, want 12400 final and no booked fare",
			ab.FarePaise, ab.FareEstimated, ab.BookedFarePaise)
	}
}

func TestPaymentLineLabel_payAsYouGo(t *testing.T) {
	day := time.Date(2026, 12, 3, 5, 0, 0, 0, time.UTC) // Thu 3 Dec, 10:30 IST
	line := domain.PaymentLine{Kind: domain.PaymentLineRide, TripType: TripPayAsYouGo, ScheduledAt: &day}
	if got := paymentLineLabel(line); got != "Pay as you go · Thu 3 Dec" {
		t.Errorf("label = %q", got)
	}
}

// containsAll reports whether s contains every part.
func containsAll(s string, parts ...string) bool {
	for _, p := range parts {
		if !strings.Contains(s, p) {
			return false
		}
	}
	return true
}
