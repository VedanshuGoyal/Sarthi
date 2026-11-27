package api

import (
	"crypto/subtle"
	"encoding/csv"
	"errors"
	"fmt"
	"log/slog"
	"net/http"
	"strconv"
	"strings"
	"time"

	"github.com/sarthi/server/internal/domain"
	"github.com/sarthi/server/internal/repository"
	"github.com/sarthi/server/internal/service"
	"github.com/sarthi/server/internal/storage"
)

// requireAdmin wraps a handler so it only runs for `Authorization: Bearer
// <ADMIN_TOKEN>`. With no admin token configured the route doesn't exist.
func requireAdmin(token string, next http.HandlerFunc) http.HandlerFunc {
	return func(w http.ResponseWriter, r *http.Request) {
		if token == "" {
			writeError(w, http.StatusNotFound, "not found")
			return
		}
		got, ok := bearerToken(r)
		if !ok || subtle.ConstantTimeCompare([]byte(got), []byte(token)) != 1 {
			writeError(w, http.StatusUnauthorized, "admin token required")
			return
		}
		next(w, r)
	}
}

// AdminHandler is Mātali's back office: what drivers are owed and the
// payouts made to them, drivers whose KYC needs a person, and the ops
// dashboard's numbers.
type AdminHandler struct {
	payouts *service.PayoutService
	kyc     *service.DriverKYCService
	notify  *service.NotifyService
	stats   *service.StatsService
	// ops runs the bookings tools and keeps the audit trail (nil: no
	// bookings routes work and nothing is audited).
	ops *service.OpsService
}

// NewAdminHandler wires the handler. notify tells drivers about KYC
// decisions and payouts; ops audits every change.
func NewAdminHandler(payouts *service.PayoutService, kyc *service.DriverKYCService, notify *service.NotifyService,
	stats *service.StatsService, ops *service.OpsService) *AdminHandler {
	return &AdminHandler{payouts: payouts, kyc: kyc, notify: notify, stats: stats, ops: ops}
}

// operator is who is calling: the name the admin page sends in
// X-Admin-Actor (the token is shared, so this is their word), and their IP.
func operator(r *http.Request) service.Operator {
	return service.Operator{Name: service.OperatorName(r.Header.Get("X-Admin-Actor")), IP: clientIP(r)}
}

// audit records a change made through a route outside OpsService.
func (h *AdminHandler) audit(r *http.Request, action, target string, details map[string]any) {
	if h.ops != nil {
		h.ops.Audit(r.Context(), operator(r), action, target, details)
	}
}

// Stats handles GET /admin/stats: counts for the ops dashboard — accounts,
// drivers by KYC status and on duty, bookings by status, completed rides
// with their fares and commission for today / 7 / 30 IST days, and the
// payouts total. Counts and paise only; no personal data.
func (h *AdminHandler) Stats(w http.ResponseWriter, r *http.Request) {
	st, err := h.stats.Stats(r.Context())
	if err != nil {
		slog.Error("admin: reading stats", "error", err)
		writeError(w, http.StatusInternalServerError, "could not load stats")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	writeJSON(w, http.StatusOK, st)
}

// DriverDocument handles GET /admin/drivers/{driverId}/documents/{kind}: the
// image itself, streamed (no signed link), for the reviewer to look at.
func (h *AdminHandler) DriverDocument(w http.ResponseWriter, r *http.Request) {
	img, err := h.kyc.ReadDocument(r.Context(), r.PathValue("driverId"), domain.DocumentKind(r.PathValue("kind")))
	switch {
	case errors.Is(err, service.ErrUnknownDocumentKind), errors.Is(err, repository.ErrDocumentNotFound),
		errors.Is(err, storage.ErrNotFound):
		writeError(w, http.StatusNotFound, "document not found")
		return
	case err != nil:
		slog.Error("admin: reading document", "error", err)
		writeError(w, http.StatusInternalServerError, "could not load the image")
		return
	}
	w.Header().Set("Content-Type", service.DocumentContentType)
	w.Header().Set("Cache-Control", "private, no-store")
	w.Write(img)
}

// KYCReviews handles GET /admin/kyc[?status=submitted|rejected|verified|incomplete]:
// drivers in that status (default submitted — the review queue), with what
// each check returned and why they weren't cleared automatically.
func (h *AdminHandler) KYCReviews(w http.ResponseWriter, r *http.Request) {
	status := domain.KYCStatus(r.URL.Query().Get("status"))
	if status == "" {
		status = domain.KYCSubmitted
	}
	switch status {
	case domain.KYCSubmitted, domain.KYCRejected, domain.KYCVerified, domain.KYCIncomplete:
	default:
		writeError(w, http.StatusBadRequest, "unknown status")
		return
	}
	reviews, err := h.kyc.ListKYCReviews(r.Context(), status)
	if err != nil {
		slog.Error("admin: listing kyc reviews", "error", err)
		writeError(w, http.StatusInternalServerError, "could not list drivers")
		return
	}
	if reviews == nil {
		reviews = []domain.KYCReview{}
	}
	writeJSON(w, http.StatusOK, map[string]any{"drivers": reviews})
}

// DecideKYC handles POST /admin/kyc/{driverId} {"status": "verified"|"rejected",
// "note": "...", "expectedStatus": "submitted"}. The note is shown to the
// driver; a rejection needs one. expectedStatus (optional) is the status the
// reviewer saw: if the driver has moved on since, the answer is 409
// kyc_changed and nothing is saved.
func (h *AdminHandler) DecideKYC(w http.ResponseWriter, r *http.Request) {
	var req struct {
		Status         string `json:"status"`
		Note           string `json:"note"`
		ExpectedStatus string `json:"expectedStatus"`
	}
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, "invalid request body")
		return
	}
	driverID, status := r.PathValue("driverId"), domain.KYCStatus(req.Status)
	err := h.kyc.DecideKYC(r.Context(), driverID, status, req.Note, domain.KYCStatus(req.ExpectedStatus))
	switch {
	case err == nil:
		h.audit(r, domain.ActionKYCDecide, driverID, map[string]any{
			"status": string(status), "note": strings.TrimSpace(req.Note), "expectedStatus": req.ExpectedStatus,
		})
		if h.notify != nil {
			h.notify.KYCDecided(r.Context(), driverID, status, strings.TrimSpace(req.Note))
		}
		w.WriteHeader(http.StatusNoContent)
	case errors.Is(err, service.ErrInvalidProfile):
		writeError(w, http.StatusBadRequest, err.Error())
	case errors.Is(err, repository.ErrDriverNotFound):
		writeError(w, http.StatusNotFound, "driver not found")
	case errors.Is(err, repository.ErrKYCChanged):
		writeErrorCode(w, http.StatusConflict, "kyc_changed", err.Error(), 0)
	default:
		slog.Error("admin: deciding kyc", "error", err)
		writeError(w, http.StatusInternalServerError, "could not save the decision")
	}
}

// duePayoutsResponse is the payouts list, read at AsOf — pass it back when
// recording each transfer.
type duePayoutsResponse struct {
	AsOf    time.Time          `json:"asOf"`
	Drivers []domain.PayoutDue `json:"drivers"`
}

// DuePayouts handles GET /admin/payouts/due[?asOf=RFC3339][&format=csv].
// The CSV has one row per driver for a bank's bulk-transfer upload; drivers
// on hold are left out of it. Neither form may be cached: both carry
// decrypted account numbers.
func (h *AdminHandler) DuePayouts(w http.ResponseWriter, r *http.Request) {
	var asOf time.Time
	if v := r.URL.Query().Get("asOf"); v != "" {
		t, err := time.Parse(time.RFC3339, v)
		if err != nil {
			writeError(w, http.StatusBadRequest, "asOf must be an RFC 3339 time")
			return
		}
		asOf = t
	}
	due, asOf, err := h.payouts.Due(r.Context(), asOf)
	if err != nil {
		slog.Error("admin: listing payouts failed", "error", err)
		writeError(w, http.StatusInternalServerError, "could not list payouts")
		return
	}
	w.Header().Set("Cache-Control", "no-store")
	if r.URL.Query().Get("format") != "csv" {
		writeJSON(w, http.StatusOK, duePayoutsResponse{AsOf: asOf, Drivers: due})
		return
	}
	w.Header().Set("Content-Type", "text/csv; charset=utf-8")
	w.Header().Set("Content-Disposition",
		fmt.Sprintf(`attachment; filename="matali-payouts-%s.csv"`, asOf.Format("20060102-1504")))
	cw := csv.NewWriter(w)
	_ = cw.Write([]string{"driver_id", "name", "phone", "rides", "amount_rupees",
		"account_holder", "account_number", "ifsc", "as_of", "bank_verified_name"})
	for _, d := range due {
		if d.OnHold {
			continue
		}
		_ = cw.Write([]string{d.DriverID, spreadsheetText(d.DriverName), d.DriverPhone, strconv.Itoa(d.Rides),
			fmt.Sprintf("%d.%02d", d.AmountPaise/100, d.AmountPaise%100),
			spreadsheetText(d.AccountHolderName), d.AccountNumber, d.IFSCCode, asOf.Format(time.RFC3339Nano),
			spreadsheetText(d.VerifiedName)})
	}
	cw.Flush()
}

// spreadsheetText makes driver-typed text safe to open in a spreadsheet: a
// cell starting with = + - @ (or a tab or carriage return) would run as a
// formula, so it gets a leading apostrophe, which shows it as plain text.
func spreadsheetText(s string) string {
	if s != "" && strings.ContainsRune("=+-@\t\r", rune(s[0])) {
		return "'" + s
	}
	return s
}

// payoutRequest records one bank transfer. AmountPaise and Rides are what
// the payouts list showed for the driver; when sent, a payout that no longer
// adds up to them is refused (409 payout_mismatch).
type payoutRequest struct {
	DriverID    string    `json:"driverId"`
	Reference   string    `json:"reference"`
	AsOf        time.Time `json:"asOf"`
	AmountPaise *int64    `json:"amountPaise,omitempty"`
	Rides       *int      `json:"rides,omitempty"`
}

// RecordPayout handles POST /admin/payouts.
func (h *AdminHandler) RecordPayout(w http.ResponseWriter, r *http.Request) {
	var req payoutRequest
	if err := decodeJSON(r, &req); err != nil {
		writeError(w, http.StatusBadRequest, `send {"driverId": "…", "reference": "UTR…", "asOf": "…"}`)
		return
	}
	p, err := h.payouts.Record(r.Context(), req.DriverID, req.Reference, req.AsOf,
		repository.ExpectedPayout{AmountPaise: req.AmountPaise, Rides: req.Rides})
	switch {
	case errors.Is(err, service.ErrInvalidPayout):
		writeError(w, http.StatusBadRequest, err.Error())
	case errors.Is(err, repository.ErrPayoutMismatch):
		writeErrorCode(w, http.StatusConflict, "payout_mismatch", err.Error(), 0)
	case errors.Is(err, repository.ErrNothingToPayOut), errors.Is(err, repository.ErrRideNotFound):
		writeErrorCode(w, http.StatusConflict, "nothing_to_pay_out", repository.ErrNothingToPayOut.Error(), 0)
	case err != nil:
		slog.Error("admin: recording payout failed", "error", err)
		writeError(w, http.StatusInternalServerError, "could not record the payout")
	default:
		h.audit(r, domain.ActionPayoutRecord, p.ID, map[string]any{
			"driverId": p.DriverID, "amountPaise": p.AmountPaise, "rides": p.Rides, "reference": p.Reference,
		})
		if h.notify != nil {
			h.notify.PayoutSent(r.Context(), p)
		}
		writeJSON(w, http.StatusCreated, map[string]domain.DriverPayout{"payout": p})
	}
}
