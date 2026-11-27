package repository

import (
	"context"
	"errors"
	"fmt"
	"time"

	"github.com/jackc/pgx/v5"
	"github.com/jackc/pgx/v5/pgconn"

	"github.com/sarthi/server/internal/domain"
)

// ErrRideNotFound is returned when no booking has the given id (including an
// id that isn't a UUID at all).
var ErrRideNotFound = errors.New("ride not found")

// ErrRideUnavailable is returned when a driver tries to accept a ride that is
// no longer open — usually because another driver took it first.
var ErrRideUnavailable = errors.New("this ride is no longer available")

// ErrRideStateConflict is returned when a ride isn't assigned to the driver,
// or isn't at the step the requested change follows from (e.g. completing a
// ride that hasn't started).
var ErrRideStateConflict = errors.New("this ride can't make that change right now")

// SQLSTATEs mapped to ErrRideNotFound: a malformed UUID in the path, and a
// decline naming a booking that doesn't exist.
const (
	invalidTextRepresentation = "22P02"
	foreignKeyViolation       = "23503"
)

// bookingColumns is the shared SELECT/RETURNING list, in bookingRow's order.
const bookingColumns = `id, user_id, trip_type, details, created_at, status,
	coalesce(driver_id::text, ''), scheduled_at, fare_paise, fare_estimated,
	accepted_at, arrived_at, started_at, completed_at, coalesce(start_otp, ''),
	cancelled_at, coalesce(cancelled_by, ''), coalesce(cancel_reason, ''),
	driver_rating, coalesce(driver_rating_note, ''),
	customer_rating, coalesce(customer_rating_note, ''),
	paid_at, coalesce(paid_paise, 0), coalesce(commission_paise, 0),
	coalesce(payout_id::text, ''),
	coalesce(cancellation_fee_paise, 0), coalesce(booked_fare_paise, 0)`

// bookingColumnsB is bookingColumns read through the `b` alias.
const bookingColumnsB = `b.id, b.user_id, b.trip_type, b.details, b.created_at, b.status,
	coalesce(b.driver_id::text, ''), b.scheduled_at, b.fare_paise, b.fare_estimated,
	b.accepted_at, b.arrived_at, b.started_at, b.completed_at, coalesce(b.start_otp, ''),
	b.cancelled_at, coalesce(b.cancelled_by, ''), coalesce(b.cancel_reason, ''),
	b.driver_rating, coalesce(b.driver_rating_note, ''),
	b.customer_rating, coalesce(b.customer_rating_note, ''),
	b.paid_at, coalesce(b.paid_paise, 0), coalesce(b.commission_paise, 0),
	coalesce(b.payout_id::text, ''),
	coalesce(b.cancellation_fee_paise, 0), coalesce(b.booked_fare_paise, 0)`

// rideColumns is bookingColumnsB plus the customer's name and phone from `u`
// and their average rating from drivers — the shape scanRide reads.
const rideColumns = bookingColumnsB + `,
	u.name, u.phone_e164,
	(SELECT avg(x.customer_rating)::float8 FROM bookings x WHERE x.user_id = b.user_id),
	(SELECT count(x.customer_rating) FROM bookings x WHERE x.user_id = b.user_id)`

// timestampColumn is the column each forward status stamps.
var timestampColumn = map[domain.RideStatus]string{
	domain.RideStatusArrived:    "arrived_at",
	domain.RideStatusInProgress: "started_at",
	domain.RideStatusCompleted:  "completed_at",
}

// DriverRideRepository reads and moves bookings through the driver-side ride
// lifecycle. Every state change is a single conditional UPDATE, so two
// drivers racing for the same ride can't both win.
type DriverRideRepository struct {
	pool DB
	// commissionBP is what Earnings takes off unpaid fares (money+ops).
	commissionBP int64
}

// NewDriverRideRepository wires the repository to a pool (or a transaction).
func NewDriverRideRepository(pool DB) *DriverRideRepository {
	return &DriverRideRepository{pool: pool}
}

// ListOpen returns unassigned rides scheduled at or after from, soonest
// first, leaving out any driverID has declined.
func (r *DriverRideRepository) ListOpen(ctx context.Context, driverID string, from time.Time, limit int) ([]domain.RideBooking, error) {
	q := `
		SELECT ` + rideColumns + `
		FROM bookings b JOIN users u ON u.id = b.user_id
		WHERE b.status = 'requested'
		  AND b.scheduled_at >= $2
		  AND NOT EXISTS (
		      SELECT 1 FROM booking_declines d
		      WHERE d.booking_id = b.id AND d.driver_id = $1)
		ORDER BY b.scheduled_at
		LIMIT $3`
	return r.queryRides(ctx, q, driverID, from, limit)
}

// RateCustomer records the stars driverID gave the customer of their
// completed ride. Each ride is rated once: [ErrRideStateConflict] if it isn't
// theirs, isn't completed or is already rated.
func (r *DriverRideRepository) RateCustomer(ctx context.Context, id, driverID string, rating domain.RideRating) error {
	tag, err := r.pool.Exec(ctx, `
		UPDATE bookings SET customer_rating = $3, customer_rating_note = nullif($4, '')
		WHERE id = $1 AND driver_id = $2 AND status = 'completed' AND customer_rating IS NULL`,
		id, driverID, rating.Stars, rating.Note)
	if err != nil {
		return rideErr(err, ErrRideNotFound, "rating customer")
	}
	if tag.RowsAffected() == 0 {
		return ErrRideStateConflict
	}
	return nil
}

// ListForDriver returns the rides assigned to driverID, latest scheduled
// first.
func (r *DriverRideRepository) ListForDriver(ctx context.Context, driverID string, limit int) ([]domain.RideBooking, error) {
	q := `
		SELECT ` + rideColumns + `
		FROM bookings b JOIN users u ON u.id = b.user_id
		WHERE b.driver_id = $1
		ORDER BY b.scheduled_at DESC
		LIMIT $2`
	return r.queryRides(ctx, q, driverID, limit)
}

// FindByID returns one ride, or [ErrRideNotFound].
func (r *DriverRideRepository) FindByID(ctx context.Context, id string) (domain.RideBooking, error) {
	q := `
		SELECT ` + rideColumns + `
		FROM bookings b JOIN users u ON u.id = b.user_id
		WHERE b.id = $1`
	rb, err := scanRide(r.pool.QueryRow(ctx, q, id))
	if err != nil {
		return domain.RideBooking{}, rideErr(err, ErrRideNotFound, "finding ride")
	}
	return rb, nil
}

// Accept assigns an open ride to driverID, issuing startOTP as the code the
// customer will give them to start it. It succeeds for exactly one driver:
// anyone after the first gets [ErrRideUnavailable].
func (r *DriverRideRepository) Accept(ctx context.Context, id, driverID string, at time.Time, startOTP string) (domain.RideBooking, error) {
	q := `
		WITH b AS (
		    UPDATE bookings
		    SET status = 'accepted', driver_id = $2, accepted_at = $3, start_otp = $4
		    WHERE id = $1 AND status = 'requested' AND driver_id IS NULL
		    RETURNING *)
		SELECT ` + rideColumns + `
		FROM b JOIN users u ON u.id = b.user_id`
	rb, err := scanRide(r.pool.QueryRow(ctx, q, id, driverID, at, startOTP))
	if err != nil {
		return domain.RideBooking{}, rideErr(err, ErrRideUnavailable, "accepting ride")
	}
	return rb, nil
}

// Advance moves driverID's ride from one status to the next, stamping the
// new status's timestamp. [ErrRideStateConflict] if the ride isn't theirs or
// isn't at from.
func (r *DriverRideRepository) Advance(ctx context.Context, id, driverID string, from, to domain.RideStatus, at time.Time) (domain.RideBooking, error) {
	col, ok := timestampColumn[to]
	if !ok {
		return domain.RideBooking{}, fmt.Errorf("advancing ride: no timestamp for status %q", to)
	}
	q := `
		WITH b AS (
		    UPDATE bookings
		    SET status = $4, ` + col + ` = $5
		    WHERE id = $1 AND driver_id = $2 AND status = $3
		    RETURNING *)
		SELECT ` + rideColumns + `
		FROM b JOIN users u ON u.id = b.user_id`
	rb, err := scanRide(r.pool.QueryRow(ctx, q, id, driverID, from, to, at))
	if err != nil {
		return domain.RideBooking{}, rideErr(err, ErrRideStateConflict, "advancing ride")
	}
	return rb, nil
}

// Complete completes driverID's trip in progress at at, at farePaise. When
// that isn't the fare as booked (the trip ran past its booked hours), the
// booked fare is kept in booked_fare_paise. [ErrRideStateConflict] if the
// ride isn't theirs or isn't in progress.
func (r *DriverRideRepository) Complete(ctx context.Context, id, driverID string, farePaise int64, at time.Time) (domain.RideBooking, error) {
	q := `
		WITH b AS (
		    UPDATE bookings
		    SET status = 'completed', completed_at = $3,
		        booked_fare_paise = CASE WHEN fare_paise IS DISTINCT FROM $4::bigint THEN fare_paise END,
		        fare_paise = $4
		    WHERE id = $1 AND driver_id = $2 AND status = 'in_progress'
		    RETURNING *)
		SELECT ` + rideColumns + `
		FROM b JOIN users u ON u.id = b.user_id`
	rb, err := scanRide(r.pool.QueryRow(ctx, q, id, driverID, at, farePaise))
	if err != nil {
		return domain.RideBooking{}, rideErr(err, ErrRideStateConflict, "completing ride")
	}
	return rb, nil
}

// NoShow closes driverID's ride as a customer no-show at at, with reason:
// cancelled by "no_show", the start code cleared. Only a ride the driver is
// waiting at the pickup of; [ErrRideStateConflict] otherwise — including
// when the customer cancelled or the trip started first.
func (r *DriverRideRepository) NoShow(ctx context.Context, id, driverID string, at time.Time, reason string) (domain.RideBooking, error) {
	q := `
		WITH b AS (
		    UPDATE bookings
		    SET status = 'cancelled', cancelled_at = $3, cancelled_by = $4,
		        cancel_reason = nullif($5, ''), start_otp = NULL
		    WHERE id = $1 AND driver_id = $2 AND status = 'arrived'
		    RETURNING *)
		SELECT ` + rideColumns + `
		FROM b JOIN users u ON u.id = b.user_id`
	rb, err := scanRide(r.pool.QueryRow(ctx, q, id, driverID, at, domain.CancelledByNoShow, reason))
	if err != nil {
		return domain.RideBooking{}, rideErr(err, ErrRideStateConflict, "closing a no-show")
	}
	return rb, nil
}

// Release hands an accepted (not yet started) ride back to the open pool and
// hides it from driverID's own feed, in one transaction.
func (r *DriverRideRepository) Release(ctx context.Context, id, driverID string) error {
	tx, err := r.pool.Begin(ctx)
	if err != nil {
		return fmt.Errorf("releasing ride: %w", err)
	}
	defer tx.Rollback(ctx) //nolint:errcheck // no-op after Commit

	tag, err := tx.Exec(ctx, `
		UPDATE bookings
		SET status = 'requested', driver_id = NULL, accepted_at = NULL, arrived_at = NULL,
		    start_otp = NULL
		WHERE id = $1 AND driver_id = $2 AND status IN ('accepted', 'arrived')`,
		id, driverID)
	if err != nil {
		return rideErr(err, ErrRideNotFound, "releasing ride")
	}
	if tag.RowsAffected() == 0 {
		return ErrRideStateConflict
	}
	if err := insertDecline(ctx, tx, id, driverID); err != nil {
		return err
	}
	if err := tx.Commit(ctx); err != nil {
		return fmt.Errorf("releasing ride: %w", err)
	}
	return nil
}

// SetStartOTP replaces the start code of driverID's ride that is waiting to
// start — used after too many wrong attempts. [ErrRideStateConflict] if the
// ride isn't theirs or has already started.
func (r *DriverRideRepository) SetStartOTP(ctx context.Context, id, driverID, startOTP string) error {
	tag, err := r.pool.Exec(ctx, `
		UPDATE bookings SET start_otp = $3
		WHERE id = $1 AND driver_id = $2 AND status IN ('accepted', 'arrived')`,
		id, driverID, startOTP)
	if err != nil {
		return rideErr(err, ErrRideNotFound, "resetting start code")
	}
	if tag.RowsAffected() == 0 {
		return ErrRideStateConflict
	}
	return nil
}

// Decline hides an open ride from driverID's feed. Declining twice is fine.
func (r *DriverRideRepository) Decline(ctx context.Context, id, driverID string) error {
	return insertDecline(ctx, r.pool, id, driverID)
}

// netShare is one completed ride's share for its driver (see
// [domain.EarningsPeriod]), with $5 the commission in basis points for
// rides not paid yet — rounded as PaymentService.commission rounds.
const netShare = `CASE
	WHEN paid_at IS NULL THEN fare_paise - (fare_paise * $5 + 5000) / 10000
	WHEN paid_mode = 'cash' THEN fare_paise
	ELSE coalesce(paid_paise, 0) - coalesce(commission_paise, 0)
END`

// SetCommissionBasisPoints sets the commission (COMMISSION_PERCENT in basis
// points) Earnings takes off rides the customer hasn't paid yet. Unset, a
// driver's net share of an unpaid ride is its whole fare.
func (r *DriverRideRepository) SetCommissionBasisPoints(bp int64) { r.commissionBP = bp }

// Earnings sums driverID's completed rides over all time and since each of
// the given window starts — the fares and the driver's net share of them —
// along with their average rating from customers (ratings are only given on
// completed rides) and where their money stands: unpaid by the customer,
// owed to the driver, or paid out. Cancellation fees count in where the
// money stands, not in the rides or fares. A ride settled in cash is never
// owed by Mātali; a waived one is, like a paid one.
func (r *DriverRideRepository) Earnings(ctx context.Context, driverID string, today, week, month time.Time) (domain.DriverEarnings, error) {
	const q = `
		SELECT
		    avg(driver_rating)::float8,
		    count(driver_rating),
		    coalesce(sum(fare_paise) FILTER (WHERE completed_at >= $2), 0),
		    count(*) FILTER (WHERE completed_at >= $2),
		    coalesce(sum(fare_paise) FILTER (WHERE completed_at >= $3), 0),
		    count(*) FILTER (WHERE completed_at >= $3),
		    coalesce(sum(fare_paise) FILTER (WHERE completed_at >= $4), 0),
		    count(*) FILTER (WHERE completed_at >= $4),
		    coalesce(sum(fare_paise) FILTER (WHERE status = 'completed'), 0),
		    count(*) FILTER (WHERE status = 'completed'),
		    coalesce(sum(` + owedPaise + `) FILTER (WHERE paid_at IS NULL), 0),
		    count(*) FILTER (WHERE paid_at IS NULL),
		    coalesce(sum(paid_paise - coalesce(commission_paise, 0)) FILTER (WHERE paid_at IS NOT NULL
		        AND payout_id IS NULL AND paid_mode IS DISTINCT FROM 'cash'), 0),
		    count(*) FILTER (WHERE paid_at IS NOT NULL AND payout_id IS NULL AND paid_mode IS DISTINCT FROM 'cash'),
		    coalesce(sum(paid_paise - coalesce(commission_paise, 0))
		        FILTER (WHERE payout_id IS NOT NULL), 0),
		    (SELECT max(p.created_at) FROM driver_payouts p WHERE p.driver_id = $1),
		    coalesce(sum(` + netShare + `) FILTER (WHERE completed_at >= $2), 0),
		    coalesce(sum(` + netShare + `) FILTER (WHERE completed_at >= $3), 0),
		    coalesce(sum(` + netShare + `) FILTER (WHERE completed_at >= $4), 0),
		    coalesce(sum(` + netShare + `) FILTER (WHERE status = 'completed'), 0)
		FROM bookings
		WHERE driver_id = $1
		  AND (status = 'completed' OR (status = 'cancelled' AND cancellation_fee_paise IS NOT NULL))`

	var (
		e       domain.DriverEarnings
		average *float64
		rated   int
	)
	err := r.pool.QueryRow(ctx, q, driverID, today, week, month, r.commissionBP).Scan(
		&average, &rated,
		&e.Today.FarePaise, &e.Today.Rides,
		&e.Week.FarePaise, &e.Week.Rides,
		&e.Month.FarePaise, &e.Month.Rides,
		&e.Total.FarePaise, &e.Total.Rides,
		&e.Payments.AwaitingCustomerPaise, &e.Payments.AwaitingCustomerRides,
		&e.Payments.DuePaise, &e.Payments.DueRides,
		&e.Payments.PaidOutPaise, &e.Payments.LastPayoutAt,
		&e.Today.NetPaise, &e.Week.NetPaise, &e.Month.NetPaise, &e.Total.NetPaise,
	)
	if err != nil {
		return domain.DriverEarnings{}, fmt.Errorf("summing earnings: %w", err)
	}
	if average != nil && rated > 0 {
		e.Rating = &domain.RatingSummary{Average: *average, Count: rated}
	}
	return e, nil
}

// DeclinedBy lists the drivers who declined ride id or handed it back.
func (r *DriverRideRepository) DeclinedBy(ctx context.Context, id string) ([]string, error) {
	rows, err := r.pool.Query(ctx,
		`SELECT driver_id::text FROM booking_declines WHERE booking_id = $1`, id)
	if err != nil {
		return nil, rideErr(err, ErrRideNotFound, "listing who declined a ride")
	}
	ids, err := pgx.CollectRows(rows, pgx.RowTo[string])
	if err != nil {
		return nil, rideErr(err, ErrRideNotFound, "listing who declined a ride")
	}
	return ids, nil
}

// execer is what insertDecline needs from a pool or a transaction.
type execer interface {
	Exec(ctx context.Context, sql string, args ...any) (pgconn.CommandTag, error)
}

func insertDecline(ctx context.Context, db execer, id, driverID string) error {
	_, err := db.Exec(ctx, `
		INSERT INTO booking_declines (booking_id, driver_id)
		VALUES ($1, $2)
		ON CONFLICT DO NOTHING`, id, driverID)
	if err != nil {
		return rideErr(err, ErrRideNotFound, "declining ride")
	}
	return nil
}

func (r *DriverRideRepository) queryRides(ctx context.Context, q string, args ...any) ([]domain.RideBooking, error) {
	rows, err := r.pool.Query(ctx, q, args...)
	if err != nil {
		return nil, fmt.Errorf("listing rides: %w", err)
	}
	defer rows.Close()

	var out []domain.RideBooking
	for rows.Next() {
		rb, err := scanRide(rows)
		if err != nil {
			return nil, fmt.Errorf("listing rides: %w", err)
		}
		out = append(out, rb)
	}
	if err := rows.Err(); err != nil {
		return nil, fmt.Errorf("listing rides: %w", err)
	}
	return out, nil
}

// rideErr maps "no row" and a malformed or dangling booking id onto the
// caller's sentinel, wrapping anything else with what was being done.
func rideErr(err, noRow error, doing string) error {
	if errors.Is(err, pgx.ErrNoRows) {
		return noRow
	}
	var pgErr *pgconn.PgError
	if errors.As(err, &pgErr) &&
		(pgErr.Code == invalidTextRepresentation || pgErr.Code == foreignKeyViolation) {
		return ErrRideNotFound
	}
	return fmt.Errorf("%s: %w", doing, err)
}

// bookingRow scans bookingColumns into b. The two ratings arrive as nullable
// stars plus a note, so they land here first and finish folds them in.
type bookingRow struct {
	b                          *domain.Booking
	driverStars, customerStars *int16
	driverNote, customerNote   string
}

// targets is the Scan destinations for bookingColumns, then extra.
func (r *bookingRow) targets(extra ...any) []any {
	b := r.b
	return append([]any{
		&b.ID, &b.UserID, &b.TripType, &b.Details, &b.CreatedAt, &b.Status,
		&b.DriverID, &b.ScheduledAt, &b.FarePaise, &b.FareEstimated,
		&b.AcceptedAt, &b.ArrivedAt, &b.StartedAt, &b.CompletedAt, &b.StartOTP,
		&b.CancelledAt, &b.CancelledBy, &b.CancelReason,
		&r.driverStars, &r.driverNote,
		&r.customerStars, &r.customerNote,
		&b.PaidAt, &b.PaidPaise, &b.CommissionPaise, &b.PayoutID,
		&b.CancellationFeePaise, &b.BookedFarePaise,
	}, extra...)
}

func (r *bookingRow) finish() {
	r.b.DriverRating = ratingOf(r.driverStars, r.driverNote)
	r.b.CustomerRating = ratingOf(r.customerStars, r.customerNote)
}

func ratingOf(stars *int16, note string) *domain.RideRating {
	if stars == nil {
		return nil
	}
	return &domain.RideRating{Stars: int(*stars), Note: note}
}

func scanBooking(row pgx.Row) (domain.Booking, error) {
	var b domain.Booking
	br := bookingRow{b: &b}
	err := row.Scan(br.targets()...)
	br.finish()
	return b, err
}

func scanRide(row pgx.Row) (domain.RideBooking, error) {
	var (
		rb      domain.RideBooking
		average *float64
	)
	br := bookingRow{b: &rb.Booking}
	c := &rb.Customer
	err := row.Scan(br.targets(&c.Name, &c.PhoneE164, &average, &c.RatingCount)...)
	br.finish()
	if c.RatingCount > 0 {
		c.Rating = average
	}
	return rb, err
}
