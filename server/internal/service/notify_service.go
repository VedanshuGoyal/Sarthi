package service

import (
	"context"
	"errors"
	"fmt"
	"log/slog"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/sarthi/server/internal/domain"
	"github.com/sarthi/server/internal/memstore"
	"github.com/sarthi/server/internal/push"
)

// ErrInvalidPushToken is returned when an app registers an empty or
// implausibly long device token.
var ErrInvalidPushToken = errors.New("push token is required")

// Android notification channels. The apps create them at start-up with the
// same ids; the channel decides the sound and that the alert pops up.
const (
	channelRideRequests = "ride_requests" // driver app
	channelRideUpdates  = "ride_updates"  // customer app
)

// Notification types, sent in the data payload so a tap opens the right tab.
const (
	pushTypeRideRequest    = "ride_request"
	pushTypeDriverAssigned = "driver_assigned"
	pushTypeDriverArrived  = "driver_arrived"
	pushTypeDriverReleased = "driver_released"
	pushTypeRideCancelled  = "ride_cancelled"
	pushTypeRideCompleted  = "ride_completed"
	pushTypePaymentPaid    = "payment_received"
	pushTypeKYCDecided     = "kyc_decided"
	pushTypeBankChanged    = "bank_account_changed"
	pushTypeNoDriverYet    = "no_driver_yet"
	pushTypeRideExpired    = "ride_expired"
	pushTypeRideReminder   = "ride_reminder"
	pushTypeDutyOff        = "duty_off"
	pushTypeRideNoShow     = "ride_no_show"
	pushTypeRideEndedEarly = "ride_ended_early"
)

const (
	// presenceFresh is how recently an online driver's app must have
	// reported in to be alerted. The driver app re-reports every 20 s while
	// on duty, so a stale entry means the app was closed without going
	// offline.
	presenceFresh = 10 * time.Minute

	// maxAlertedDrivers caps one request's fan-out: the nearest this many
	// drivers who could take the ride.
	maxAlertedDrivers = 200

	// fewNearbyDrivers is how many fresh nearby drivers who could take a ride
	// count as enough: with fewer, every verified driver with the app
	// installed is alerted too (my estimate for launch, when drivers are few
	// and their apps mostly in the background).
	fewNearbyDrivers = 5

	// pushTimeout bounds one event's sends.
	pushTimeout = 30 * time.Second

	maxPushTokenLen = 4096
)

// PushTokenStore persists app installs' push tokens
// (repository.PushTokenRepository).
type PushTokenStore interface {
	SaveForUser(ctx context.Context, userID, token string) error
	SaveForDriver(ctx context.Context, driverID, token string) error
	DeleteForUser(ctx context.Context, userID, token string) error
	DeleteForDriver(ctx context.Context, driverID, token string) error
	Delete(ctx context.Context, token string) error
	ForUser(ctx context.Context, userID string) ([]string, error)
	ForDrivers(ctx context.Context, driverIDs []string) (map[string][]string, error)
	// VerifiedDriversWithTokens lists up to limit KYC-verified drivers who
	// have the app installed, most recently registered install first.
	VerifiedDriversWithTokens(ctx context.Context, limit int) ([]string, error)
}

// DeclineReader says who passed on a ride: declined it in their feed or
// handed it back (repository.DriverRideRepository).
type DeclineReader interface {
	DeclinedBy(ctx context.Context, rideID string) ([]string, error)
}

// NearbyDriverFinder searches the live presence index
// (memstore.DriverTracker).
type NearbyDriverFinder interface {
	FindNearbyDrivers(lat, lng, radiusMeters float64, seenSince time.Time, limit int) ([]memstore.NearbyDriver, error)
}

// NotifyService sends the apps' push notifications, Uber-style:
//
//   - a customer books → every online driver within requestRadiusM of the
//     pickup who could take it gets "New ride request";
//   - a driver accepts → the customer gets "Driver assigned";
//   - the driver marks they're at the pickup → "Your driver has arrived";
//   - the driver hands the ride back → "Your driver cancelled", and the
//     other nearby drivers get the request again while it's still open;
//   - the customer cancels a ride a driver had taken → "Ride cancelled" to
//     that driver;
//   - the driver completes the trip → "Trip complete", asking the customer
//     to pay by UPI in the app;
//   - the customer pays → "Payment received" to the driver.
//
// Sends run in the background so a slow push never delays the booking or
// accept response. Without a sender (no FCM credentials) nothing is sent,
// but device tokens are still collected for when one is configured.
type NotifyService struct {
	tokens   PushTokenStore
	sender   push.Sender
	drivers  NearbyDriverFinder
	profiles DriverProfileReader
	declines DeclineReader
	now      func() time.Time
	wg       sync.WaitGroup

	// fallbackBelow is fewNearbyDrivers; tests set 0 to see nearby drivers
	// alone.
	fallbackBelow int
}

// SetDeclines lets ride requests skip the drivers who passed on a ride.
// Without it, a re-alert reaches them again.
func (s *NotifyService) SetDeclines(d DeclineReader) { s.declines = d }

// NewNotifyService wires the service. sender may be nil (pushes off).
func NewNotifyService(tokens PushTokenStore, sender push.Sender, drivers NearbyDriverFinder, profiles DriverProfileReader) *NotifyService {
	return &NotifyService{
		tokens:   tokens,
		sender:   sender,
		drivers:  drivers,
		profiles: profiles,
		now:      time.Now,

		fallbackBelow: fewNearbyDrivers,
	}
}

// RegisterUserDevice records token as userID's customer-app install.
func (s *NotifyService) RegisterUserDevice(ctx context.Context, userID, token string) error {
	token, err := cleanPushToken(token)
	if err != nil {
		return err
	}
	return s.tokens.SaveForUser(ctx, userID, token)
}

// ForgetUserDevice drops userID's install token (sign-out).
func (s *NotifyService) ForgetUserDevice(ctx context.Context, userID, token string) error {
	token, err := cleanPushToken(token)
	if err != nil {
		return err
	}
	return s.tokens.DeleteForUser(ctx, userID, token)
}

// RegisterDriverDevice records token as driverID's driver-app install.
func (s *NotifyService) RegisterDriverDevice(ctx context.Context, driverID, token string) error {
	token, err := cleanPushToken(token)
	if err != nil {
		return err
	}
	return s.tokens.SaveForDriver(ctx, driverID, token)
}

// ForgetDriverDevice drops driverID's install token (sign-out).
func (s *NotifyService) ForgetDriverDevice(ctx context.Context, driverID, token string) error {
	token, err := cleanPushToken(token)
	if err != nil {
		return err
	}
	return s.tokens.DeleteForDriver(ctx, driverID, token)
}

// RideRequested alerts the drivers who could take booking b: online, near
// its pickup, KYC-cleared and driving its gearbox. Each sees how far away
// the pickup is.
func (s *NotifyService) RideRequested(ctx context.Context, b domain.Booking, plan tripPlan) {
	s.background(ctx, func(ctx context.Context) {
		s.alertDrivers(ctx, b, plan, "")
	})
}

// DriverReleased tells the customer their driver handed booking b back and,
// while it's still open to drivers, alerts the other drivers near it.
func (s *NotifyService) DriverReleased(ctx context.Context, b domain.Booking, plan tripPlan, driverID string) {
	s.background(ctx, func(ctx context.Context) {
		name := s.driverName(ctx, driverID)
		if name == "" {
			name = "Your driver"
		}
		open := plan.ScheduledAt.Add(-acceptCutoff).After(s.now())
		body := fmt.Sprintf("%s can't make your ride on %s. We're finding you another driver.",
			name, formatWhen(plan.ScheduledAt))
		if !open {
			body = fmt.Sprintf("%s can't make your ride on %s, and it starts too soon to find another driver. Please book again.",
				name, formatWhen(plan.ScheduledAt))
		}
		s.tellCustomer(ctx, b.UserID, b.ID, pushTypeDriverReleased, "Your driver cancelled", body,
			max(plan.ScheduledAt.Sub(s.now()), 10*time.Minute))
		if open {
			s.alertDrivers(ctx, b, plan, driverID)
		}
	})
}

// alertDrivers sends "New ride request" for b to every eligible online
// driver near its pickup — and, when few of those are about, to every
// verified driver with the app installed — except skip and anyone who
// declined or handed the ride back.
func (s *NotifyService) alertDrivers(ctx context.Context, b domain.Booking, plan tripPlan, skip string) {
	closesIn := plan.ScheduledAt.Add(-acceptCutoff).Sub(s.now())
	if closesIn <= 0 {
		return
	}
	passed := s.passedOn(ctx, b.ID)
	if skip != "" {
		passed[skip] = true
	}
	eligible := func(driverID string) bool {
		if passed[driverID] {
			return false
		}
		p, err := s.profiles.FindProfile(ctx, driverID)
		return err == nil && clearedToDrive(p, s.now()) == nil && canDrive(p.Transmission, plan.Car)
	}

	// Only fresh positions, and no cap until eligibility is known: the cap
	// counts drivers who could take the ride, so nearer stale or ineligible
	// ones can't crowd them out.
	// Lock screens show this to every driver near the ride, before anyone
	// has taken it: the area, not the address (see coarseRide).
	pickup := coarsePlace(plan.Pickup)
	nearby, err := s.drivers.FindNearbyDrivers(pickup.Lat, pickup.Lng, requestRadiusM,
		s.now().Add(-presenceFresh), 0)
	if err != nil {
		slog.WarnContext(ctx, "push: finding drivers for request failed", "rideId", b.ID, "error", err)
	}
	distance := map[string]float64{}
	var ids []string
	for _, n := range nearby {
		if len(ids) == maxAlertedDrivers {
			break
		}
		if eligible(n.Driver.ID) {
			ids = append(ids, n.Driver.ID)
			distance[n.Driver.ID] = n.DistanceM
		}
	}
	// Rides are booked hours ahead, but presence only knows drivers whose
	// app reported in the last few minutes — a phone in a pocket stops
	// reporting. When few of those are near, ask the rest too.
	if len(ids) < s.fallbackBelow {
		ids = s.withFallbackDrivers(ctx, b.ID, ids, eligible)
	}
	if len(ids) == 0 {
		slog.InfoContext(ctx, "push: no drivers to alert for request", "rideId", b.ID)
		return
	}
	byDriver, err := s.tokens.ForDrivers(ctx, ids)
	if err != nil {
		slog.WarnContext(ctx, "push: loading driver tokens failed", "rideId", b.ID, "error", err)
		return
	}

	fare, estimated := b.FarePaise, b.FareEstimated
	if fare == 0 {
		fare, estimated = plan.Fare()
	}
	title := "New ride request · " + formatFare(fare, estimated)
	label := tripLabel(b.TripType, plan)
	if plan.Meter != nil {
		// No fare yet: what it starts at, and the rate.
		title = "New ride request · from " + formatFare(plan.Meter.MinFarePaise, false)
		label += ", " + meterRateText(*plan.Meter)
	}
	sent := 0
	for driverID, tokens := range byDriver {
		body := formatWhen(plan.ScheduledAt) + " · " + label
		d, near := distance[driverID]
		if near {
			body += " · " + formatDistance(d) + " away"
		}
		if pickup.Address != "" {
			body += "\nPickup area: " + pickup.Address
		}
		if !near {
			body += "\nGo on duty in the app to see it."
		}
		for _, token := range tokens {
			if s.send(ctx, push.Message{
				Token:   token,
				Title:   title,
				Body:    body,
				Channel: channelRideRequests,
				Tag:     "ride-" + b.ID,
				Data:    map[string]string{"type": pushTypeRideRequest, "rideId": b.ID},
				TTL:     closesIn,
			}) {
				sent++
			}
		}
	}
	slog.InfoContext(ctx, "push: ride request sent", "rideId", b.ID, "drivers", len(byDriver),
		"nearby", len(distance), "devices", sent)
}

// withFallbackDrivers adds to ids, up to maxAlertedDrivers, the verified
// drivers with the app installed who pass eligible and aren't in ids yet.
func (s *NotifyService) withFallbackDrivers(ctx context.Context, rideID string, ids []string, eligible func(string) bool) []string {
	all, err := s.tokens.VerifiedDriversWithTokens(ctx, maxAlertedDrivers)
	if err != nil {
		slog.WarnContext(ctx, "push: listing drivers for request failed", "rideId", rideID, "error", err)
		return ids
	}
	have := map[string]bool{}
	for _, id := range ids {
		have[id] = true
	}
	for _, id := range all {
		if len(ids) == maxAlertedDrivers {
			break
		}
		if !have[id] && eligible(id) {
			ids = append(ids, id)
			have[id] = true
		}
	}
	return ids
}

// passedOn is the set of drivers who declined ride rideID or handed it
// back, so a re-alert doesn't ask them again. Empty when unknown.
func (s *NotifyService) passedOn(ctx context.Context, rideID string) map[string]bool {
	out := map[string]bool{}
	if s.declines == nil {
		return out
	}
	ids, err := s.declines.DeclinedBy(ctx, rideID)
	if err != nil {
		slog.WarnContext(ctx, "push: reading who declined a ride failed", "rideId", rideID, "error", err)
		return out
	}
	for _, id := range ids {
		out[id] = true
	}
	return out
}

// DriverAssigned tells customer userID that driverName took their ride.
func (s *NotifyService) DriverAssigned(ctx context.Context, userID string, ride domain.DriverRide, driverName string) {
	s.background(ctx, func(ctx context.Context) {
		name := strings.TrimSpace(driverName)
		if name == "" {
			name = "A driver"
		}
		body := fmt.Sprintf("%s is your driver for %s.", name, formatWhen(ride.ScheduledAt))
		if ride.Pickup.Address != "" {
			body += "\nPickup: " + ride.Pickup.Address
		}
		s.tellCustomer(ctx, userID, ride.ID, pushTypeDriverAssigned, "Driver assigned", body,
			max(ride.ScheduledAt.Sub(s.now()), 10*time.Minute))
	})
}

// DriverArrived tells customer userID that their driver is at the pickup.
// The start code stays in the app, off the lock screen.
func (s *NotifyService) DriverArrived(ctx context.Context, userID, driverID string, ride domain.DriverRide) {
	s.background(ctx, func(ctx context.Context) {
		name := s.driverName(ctx, driverID)
		if name == "" {
			name = "Your driver"
		}
		body := name + " is at the pickup. Share the start code from the app to begin."
		if ride.Pickup.Address != "" {
			body += "\nPickup: " + ride.Pickup.Address
		}
		s.tellCustomer(ctx, userID, ride.ID, pushTypeDriverArrived, "Your driver has arrived", body, 30*time.Minute)
	})
}

// RideCompleted tells customer userID their trip is over and what to pay.
func (s *NotifyService) RideCompleted(ctx context.Context, userID string, ride domain.DriverRide) {
	s.background(ctx, func(ctx context.Context) {
		body := "Thanks for riding with Mātali."
		if ride.FarePaise > 0 {
			body = fmt.Sprintf("Pay %s by UPI in the app.", formatFare(ride.FarePaise, false))
		}
		s.tellCustomer(ctx, userID, ride.ID, pushTypeRideCompleted, "Trip complete", body, 24*time.Hour)
	})
}

// CustomerNoShow tells customer userID their driver waited at the pickup
// and closed the ride because they never came.
func (s *NotifyService) CustomerNoShow(ctx context.Context, userID string, ride domain.DriverRide) {
	s.background(ctx, func(ctx context.Context) {
		body := fmt.Sprintf("Your driver waited at the pickup for your ride on %s, but you didn't arrive, "+
			"so it was closed as a no-show. Book again when you're ready.", formatWhen(ride.ScheduledAt))
		s.tellCustomer(ctx, userID, ride.ID, pushTypeRideNoShow, "Ride closed: no-show", body, 24*time.Hour)
	})
}

// PaymentReceived tells the driver of booking b that the customer paid.
func (s *NotifyService) PaymentReceived(ctx context.Context, b domain.Booking) {
	if b.DriverID == "" {
		return
	}
	s.background(ctx, func(ctx context.Context) {
		body := fmt.Sprintf("The customer paid %s for the ride on %s.",
			formatFare(b.PaidPaise, false), formatWhen(scheduledOrCreated(b)))
		if share := b.PaidPaise - b.CommissionPaise; share != b.PaidPaise {
			body += fmt.Sprintf("\nYour share: %s, in your next payout.", formatFare(share, false))
		} else {
			body += "\nIt comes to you in your next payout."
		}
		byDriver, err := s.tokens.ForDrivers(ctx, []string{b.DriverID})
		if err != nil {
			slog.WarnContext(ctx, "push: loading driver tokens failed", "rideId", b.ID, "error", err)
			return
		}
		sent := 0
		for _, token := range byDriver[b.DriverID] {
			if s.send(ctx, push.Message{
				Token:   token,
				Title:   "Payment received",
				Body:    body,
				Channel: channelRideRequests,
				Tag:     "ride-" + b.ID,
				Data:    map[string]string{"type": pushTypePaymentPaid, "rideId": b.ID},
				TTL:     24 * time.Hour,
			}) {
				sent++
			}
		}
		slog.InfoContext(ctx, "push: driver update sent", "type", pushTypePaymentPaid, "rideId", b.ID, "devices", sent)
	})
}

// KYCDecided tells a driver what a reviewer decided about their documents:
// cleared to drive, or what to fix (note).
func (s *NotifyService) KYCDecided(ctx context.Context, driverID string, status domain.KYCStatus, note string) {
	title, body := "You're verified", "You can go online and take rides now."
	if status != domain.KYCVerified {
		title, body = "Your documents need attention", note
		if body == "" {
			body = "Open the app to see what to fix."
		}
	}
	s.background(ctx, func(ctx context.Context) {
		byDriver, err := s.tokens.ForDrivers(ctx, []string{driverID})
		if err != nil {
			slog.WarnContext(ctx, "push: loading driver tokens failed", "driverId", driverID, "error", err)
			return
		}
		sent := 0
		for _, token := range byDriver[driverID] {
			if s.send(ctx, push.Message{
				Token:   token,
				Title:   title,
				Body:    body,
				Channel: channelRideRequests,
				Tag:     "kyc",
				Data:    map[string]string{"type": pushTypeKYCDecided, "status": string(status)},
				TTL:     7 * 24 * time.Hour,
			}) {
				sent++
			}
		}
		slog.InfoContext(ctx, "push: driver update sent", "type", pushTypeKYCDecided, "driverId", driverID, "devices", sent)
	})
}

// BankAccountChanged tells a driver their payout account was just set to
// the one ending last4, so a change they didn't make — someone else holding
// their session — doesn't go unnoticed until a payout goes astray.
func (s *NotifyService) BankAccountChanged(ctx context.Context, driverID, last4 string) {
	body := fmt.Sprintf("Your earnings will now be paid to the account ending %s. "+
		"If you didn't make this change, contact Mātali support right away.", last4)
	s.background(ctx, func(ctx context.Context) {
		byDriver, err := s.tokens.ForDrivers(ctx, []string{driverID})
		if err != nil {
			slog.WarnContext(ctx, "push: loading driver tokens failed", "driverId", driverID, "error", err)
			return
		}
		sent := 0
		for _, token := range byDriver[driverID] {
			if s.send(ctx, push.Message{
				Token:   token,
				Title:   "Bank account changed",
				Body:    body,
				Channel: channelRideRequests,
				Tag:     "bank-account",
				Data:    map[string]string{"type": pushTypeBankChanged},
				TTL:     7 * 24 * time.Hour,
			}) {
				sent++
			}
		}
		slog.InfoContext(ctx, "push: driver update sent", "type", pushTypeBankChanged, "driverId", driverID, "devices", sent)
	})
}

// scheduledOrCreated is when b was for: its start, else when it was booked.
func scheduledOrCreated(b domain.Booking) time.Time {
	if b.ScheduledAt != nil {
		return *b.ScheduledAt
	}
	return b.CreatedAt
}

// RideEndedEarly tells the driver of b that the customer ended the trip
// before its booked end, and what it's charged for the time used.
func (s *NotifyService) RideEndedEarly(ctx context.Context, b domain.Booking, plan tripPlan) {
	if b.DriverID == "" {
		return
	}
	s.background(ctx, func(ctx context.Context) {
		body := fmt.Sprintf("The customer ended the trip. They pay %s for the time used (booked %s).",
			formatFare(b.FarePaise, false), formatFare(b.BookedFarePaise, false))
		if plan.Meter != nil {
			// Pay as you go: nothing was booked to compare with.
			body = fmt.Sprintf("The customer ended the trip. They pay %s.", formatFare(b.FarePaise, false))
			if b.StartedAt != nil && b.CompletedAt != nil {
				body = fmt.Sprintf("The customer ended the trip. They pay %s for %d min.",
					formatFare(b.FarePaise, false), meteredFare(plan, *b.StartedAt, *b.CompletedAt).Minutes)
			}
		}
		s.tellDriver(ctx, b.DriverID, b.ID, pushTypeRideEndedEarly, "Trip ended by the customer", body, 24*time.Hour)
	})
}

// RideCancelled tells the driver who had booking b that the customer
// cancelled it, and why if they said.
func (s *NotifyService) RideCancelled(ctx context.Context, b domain.Booking, plan tripPlan) {
	if b.DriverID == "" {
		return
	}
	s.background(ctx, func(ctx context.Context) {
		body := fmt.Sprintf("The customer cancelled their ride on %s (%s).",
			formatWhen(plan.ScheduledAt), tripLabel(b.TripType, plan))
		if b.CancelReason != "" {
			body += "\nReason: " + b.CancelReason
		}
		if b.CancellationFeePaise > 0 {
			body += fmt.Sprintf("\nThey pay a %s cancellation fee; your share comes with your payout.",
				formatFare(b.CancellationFeePaise, false))
		}
		byDriver, err := s.tokens.ForDrivers(ctx, []string{b.DriverID})
		if err != nil {
			slog.WarnContext(ctx, "push: loading driver tokens failed", "rideId", b.ID, "error", err)
			return
		}
		sent := 0
		for _, token := range byDriver[b.DriverID] {
			if s.send(ctx, push.Message{
				Token:   token,
				Title:   "Ride cancelled",
				Body:    body,
				Channel: channelRideRequests,
				Tag:     "ride-" + b.ID,
				Data:    map[string]string{"type": pushTypeRideCancelled, "rideId": b.ID},
				TTL:     max(plan.ScheduledAt.Sub(s.now()), 10*time.Minute),
			}) {
				sent++
			}
		}
		slog.InfoContext(ctx, "push: driver update sent", "type", pushTypeRideCancelled, "rideId", b.ID, "devices", sent)
	})
}

// RealertDrivers sends open booking b's "new ride request" again to the
// drivers who could take it — the watchdog's re-broadcast for a ride nobody
// has taken hours before it starts.
func (s *NotifyService) RealertDrivers(ctx context.Context, b domain.Booking, plan tripPlan) {
	s.background(ctx, func(ctx context.Context) {
		s.alertDrivers(ctx, b, plan, "")
	})
}

// NoDriverYet tells the customer that no driver has taken open booking b
// yet, an hour before it starts, and until when Mātali keeps looking.
func (s *NotifyService) NoDriverYet(ctx context.Context, b domain.Booking, plan tripPlan) {
	s.background(ctx, func(ctx context.Context) {
		closes := plan.ScheduledAt.Add(-acceptCutoff)
		body := fmt.Sprintf("No driver has taken your ride on %s yet. We're alerting more drivers "+
			"and will keep looking until %s.", formatWhen(plan.ScheduledAt), formatClock(closes))
		s.tellCustomer(ctx, b.UserID, b.ID, pushTypeNoDriverYet, "Still finding your driver", body,
			max(closes.Sub(s.now()), 10*time.Minute))
	})
}

// NoDriverFound tells the customer that booking b closed to drivers with
// nobody taking it.
func (s *NotifyService) NoDriverFound(ctx context.Context, b domain.Booking, plan tripPlan) {
	s.background(ctx, func(ctx context.Context) {
		body := fmt.Sprintf("We couldn't find a driver for your ride on %s. "+
			"Please book again for a later time.", formatWhen(plan.ScheduledAt))
		s.tellCustomer(ctx, b.UserID, b.ID, pushTypeRideExpired, "No driver found", body, time.Hour)
	})
}

// RideReminder reminds the driver and the customer of accepted booking b
// that it starts soon (the watchdog sends it an hour ahead). The driver is
// asked to open the app, which is what starts sharing their position on
// the customer's map.
func (s *NotifyService) RideReminder(ctx context.Context, b domain.Booking, plan tripPlan) {
	if b.DriverID == "" {
		return
	}
	s.background(ctx, func(ctx context.Context) {
		ttl := max(plan.ScheduledAt.Sub(s.now()), 10*time.Minute)
		title := "Your ride starts " + formatUntil(plan.ScheduledAt.Sub(s.now()))

		driverBody := fmt.Sprintf("%s · %s.", formatWhen(plan.ScheduledAt), tripLabel(b.TripType, plan))
		if plan.Pickup.Address != "" {
			driverBody += "\nPickup: " + plan.Pickup.Address
		}
		driverBody += "\nOpen Mātali Saathi so the customer can see you on the way."
		s.tellDriver(ctx, b.DriverID, b.ID, pushTypeRideReminder, title, driverBody, ttl)

		name := s.driverName(ctx, b.DriverID)
		if name == "" {
			name = "Your driver"
		}
		customerBody := fmt.Sprintf("%s is driving for you at %s. You can follow them on the map in the app from now.",
			name, formatClock(plan.ScheduledAt))
		s.tellCustomer(ctx, b.UserID, b.ID, pushTypeRideReminder, title, customerBody, ttl)
	})
}

// DutyEnded tells driverID the server took them off duty because their app
// had gone silent, and how to get ride requests again.
func (s *NotifyService) DutyEnded(ctx context.Context, driverID string) {
	s.background(ctx, func(ctx context.Context) {
		byDriver, err := s.tokens.ForDrivers(ctx, []string{driverID})
		if err != nil {
			slog.WarnContext(ctx, "push: loading driver tokens failed", "driverId", driverID, "error", err)
			return
		}
		body := fmt.Sprintf("Mātali Saathi hasn't checked in for %d hours, so we've taken you off duty. "+
			"Open the app and go on duty to get ride requests near you again.", int(dutySilence.Hours()))
		sent := 0
		for _, token := range byDriver[driverID] {
			if s.send(ctx, push.Message{
				Token:   token,
				Title:   "You're off duty",
				Body:    body,
				Channel: channelRideRequests,
				Tag:     "duty",
				Data:    map[string]string{"type": pushTypeDutyOff},
				TTL:     12 * time.Hour,
			}) {
				sent++
			}
		}
		slog.InfoContext(ctx, "push: driver update sent", "type", pushTypeDutyOff, "driverId", driverID, "devices", sent)
	})
}

// tellDriver sends one ride update to every install of driverID.
func (s *NotifyService) tellDriver(ctx context.Context, driverID, rideID, kind, title, body string, ttl time.Duration) {
	byDriver, err := s.tokens.ForDrivers(ctx, []string{driverID})
	if err != nil {
		slog.WarnContext(ctx, "push: loading driver tokens failed", "rideId", rideID, "error", err)
		return
	}
	sent := 0
	for _, token := range byDriver[driverID] {
		if s.send(ctx, push.Message{
			Token:   token,
			Title:   title,
			Body:    body,
			Channel: channelRideRequests,
			Tag:     "ride-" + rideID,
			Data:    map[string]string{"type": kind, "rideId": rideID},
			TTL:     ttl,
		}) {
			sent++
		}
	}
	slog.InfoContext(ctx, "push: driver update sent", "type", kind, "rideId", rideID, "devices", sent)
}

// tellCustomer sends one ride update to every install of userID.
func (s *NotifyService) tellCustomer(ctx context.Context, userID, rideID, kind, title, body string, ttl time.Duration) {
	tokens, err := s.tokens.ForUser(ctx, userID)
	if err != nil {
		slog.WarnContext(ctx, "push: loading customer tokens failed", "rideId", rideID, "error", err)
		return
	}
	sent := 0
	for _, token := range tokens {
		if s.send(ctx, push.Message{
			Token:   token,
			Title:   title,
			Body:    body,
			Channel: channelRideUpdates,
			Tag:     "ride-" + rideID,
			Data:    map[string]string{"type": kind, "rideId": rideID},
			TTL:     ttl,
		}) {
			sent++
		}
	}
	slog.InfoContext(ctx, "push: customer update sent", "type", kind, "rideId", rideID, "devices", sent)
}

// driverName is driverID's name from KYC, or "" if it can't be read.
func (s *NotifyService) driverName(ctx context.Context, driverID string) string {
	p, err := s.profiles.FindProfile(ctx, driverID)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(p.FullName)
}

// Wait blocks until in-flight sends finish (graceful shutdown).
func (s *NotifyService) Wait() { s.wg.Wait() }

// background runs fn off the request path with its own deadline, detached
// from the request's cancellation. No-op when pushes are off.
func (s *NotifyService) background(ctx context.Context, fn func(context.Context)) {
	if s.sender == nil {
		return
	}
	ctx = context.WithoutCancel(ctx)
	s.wg.Add(1)
	go func() {
		defer s.wg.Done()
		ctx, cancel := context.WithTimeout(ctx, pushTimeout)
		defer cancel()
		fn(ctx)
	}()
}

// pushRetryWaits are the pauses before a second and third try at a push the
// provider couldn't take for a moment (FCM asks for backoff on 429 and 5xx).
var pushRetryWaits = []time.Duration{time.Second, 4 * time.Second}

// send delivers m, forgetting its token if FCM says the install is gone and
// trying again (see pushRetryWaits) after a temporary failure.
func (s *NotifyService) send(ctx context.Context, m push.Message) bool {
	err := s.sender.Send(ctx, m)
	for _, wait := range pushRetryWaits {
		if !errors.Is(err, push.ErrTemporary) {
			break
		}
		select {
		case <-ctx.Done():
			slog.WarnContext(ctx, "push: send failed", "channel", m.Channel, "error", err)
			return false
		case <-time.After(wait):
		}
		err = s.sender.Send(ctx, m)
	}
	if errors.Is(err, push.ErrUnregistered) {
		if err := s.tokens.Delete(ctx, m.Token); err != nil {
			slog.WarnContext(ctx, "push: dropping dead token failed", "error", err)
		}
		return false
	}
	if err != nil {
		slog.WarnContext(ctx, "push: send failed", "channel", m.Channel, "error", err)
		return false
	}
	return true
}

func cleanPushToken(token string) (string, error) {
	token = strings.TrimSpace(token)
	if token == "" || len(token) > maxPushTokenLen {
		return "", ErrInvalidPushToken
	}
	return token, nil
}

// tripLabel names the trip the way the apps do.
func tripLabel(tripType string, plan tripPlan) string {
	switch tripType {
	case TripRoundTrip:
		if plan.Hours > 0 {
			return fmt.Sprintf("Round trip, %d h", plan.Hours)
		}
		return "Round trip"
	case TripOneWay:
		return "One way"
	case TripPayAsYouGo:
		return "Pay as you go"
	case TripMultiStop:
		if n := len(plan.Stops); n == 1 {
			return "Multi-stop, 1 stop"
		} else if n > 1 {
			return fmt.Sprintf("Multi-stop, %d stops", n)
		}
		return "Multi-stop"
	default:
		return "Ride"
	}
}

// meterRateText is a pay-as-you-go rate in a few words: "₹2/min after 15 min".
func meterRateText(r meterRate) string {
	return fmt.Sprintf("%s/min after %d min", formatFare(r.PerMinutePaise, false), r.IncludedMinutes)
}

// formatWhen renders a start time in IST, e.g. "Mon 26 Oct, 10:30 AM".
func formatWhen(t time.Time) string {
	return t.In(ist).Format("Mon 2 Jan, 3:04 PM")
}

// formatClock renders a time of day in IST, e.g. "9:30 AM".
func formatClock(t time.Time) string {
	return t.In(ist).Format("3:04 PM")
}

// formatUntil renders how far off something is, to the minute: "in 1 hour",
// "in 45 min", "in 2 h 10 min", or "now".
func formatUntil(d time.Duration) string {
	m := int(d.Round(time.Minute) / time.Minute)
	switch {
	case m <= 0:
		return "now"
	case m == 60:
		return "in 1 hour"
	case m < 60:
		return fmt.Sprintf("in %d min", m)
	case m%60 == 0:
		return fmt.Sprintf("in %d h", m/60)
	default:
		return fmt.Sprintf("in %d h %d min", m/60, m%60)
	}
}

// formatDistance renders metres as "800 m" or "3.2 km".
func formatDistance(m float64) string {
	if m < 1000 {
		return fmt.Sprintf("%d m", int(m/100+0.5)*100)
	}
	return strconv.FormatFloat(m/1000, 'f', 1, 64) + " km"
}

// formatFare renders paise as whole rupees with Indian digit grouping, e.g.
// "₹1,23,400", prefixed "~" when estimated.
func formatFare(paise int64, estimated bool) string {
	digits := strconv.FormatInt((paise+50)/100, 10)
	if len(digits) > 3 {
		head, tail := digits[:len(digits)-3], digits[len(digits)-3:]
		var groups []string
		for len(head) > 2 {
			groups = append([]string{head[len(head)-2:]}, groups...)
			head = head[:len(head)-2]
		}
		groups = append([]string{head}, groups...)
		digits = strings.Join(groups, ",") + "," + tail
	}
	if estimated {
		return "~₹" + digits
	}
	return "₹" + digits
}
