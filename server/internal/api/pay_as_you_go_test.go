package api

import (
	"context"
	"encoding/json"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"

	"github.com/sarthi/server/internal/domain"
	"github.com/sarthi/server/internal/service"
)

// payAsYouGoBody is a pay-as-you-go booking two days out, as the customer
// app posts it; rate and car are spliced in as given ("" leaves one out).
func payAsYouGoBody(rate, car string) string {
	start := time.Now().Add(48 * time.Hour).In(time.FixedZone("IST", 5*60*60+30*60))
	start = time.Date(start.Year(), start.Month(), start.Day(), 10, 0, 0, 0, start.Location())
	return `{"tripType":"payAsYouGo","details":{"pickup":{"address":"India Gate",` +
		`"point":{"latitude":28.611,"longitude":77.2345}},` +
		`"scheduledAt":"` + start.Format("2006-01-02T15:04:05") + `"` + car + rate + `}}`
}

const (
	sedanCar     = `,"car":{"registration":"DL01AB1234","carType":"sedan","transmission":"automatic"}`
	standardRate = `,"minFarePaise":6000,"includedMinutes":15,"perMinutePaise":200`
)

// meterListStore lists one stored booking for GET /me/bookings.
type meterListStore struct {
	submitStore
	listed []domain.UserBooking
}

func (s *meterListStore) ListForUser(context.Context, string, int) ([]domain.UserBooking, error) {
	return s.listed, nil
}

// HUMAN REVIEW REQUIRED: fare maths. POST /me/bookings takes a
// pay-as-you-go trip at the server's rate, refuses another rate
// (fare_mismatch) or no car (car_required, whatever the build), and
// GET /me/bookings shows the rate under "meter".
func TestSubmitBookingRoute_payAsYouGo(t *testing.T) {
	for _, tc := range []struct {
		name     string
		body     string
		xBuild   string
		wantCode int
		wantErr  string
	}{
		{"the app's rate", payAsYouGoBody(standardRate, sedanCar), "13", http.StatusAccepted, ""},
		{"no rate sent", payAsYouGoBody("", sedanCar), "13", http.StatusAccepted, ""},
		{"a cheaper minute", payAsYouGoBody(`,"minFarePaise":6000,"includedMinutes":15,"perMinutePaise":100`, sedanCar),
			"13", http.StatusBadRequest, "fare_mismatch"},
		{"no car, no build headers", payAsYouGoBody(standardRate, ""), "", http.StatusBadRequest, "car_required"},
	} {
		t.Run(tc.name, func(t *testing.T) {
			store := &submitStore{}
			req := httptest.NewRequest(http.MethodPost, "/me/bookings", strings.NewReader(tc.body))
			if tc.xBuild != "" {
				req.Header.Set("X-App", AppUser)
				req.Header.Set("X-Build", tc.xBuild)
			}
			req = req.WithContext(context.WithValue(req.Context(), userIDKey, "u1"))
			rec := httptest.NewRecorder()
			NewBookingHandler(service.NewBookingService(store, nil, nil, nil)).Submit(rec, req)

			if rec.Code != tc.wantCode {
				t.Fatalf("status %d, want %d: %s", rec.Code, tc.wantCode, rec.Body)
			}
			if stored := store.inserts == 1; stored != (tc.wantCode == http.StatusAccepted) {
				t.Errorf("inserts = %d", store.inserts)
			}
			if tc.wantErr == "" {
				return
			}
			var body map[string]any
			if err := json.Unmarshal(rec.Body.Bytes(), &body); err != nil || body["code"] != tc.wantErr {
				t.Errorf("body = %s, want code %s", rec.Body, tc.wantErr)
			}
		})
	}

	t.Run("listed with its meter", func(t *testing.T) {
		var req struct {
			Details map[string]any `json:"details"`
		}
		if err := json.Unmarshal([]byte(payAsYouGoBody(standardRate, sedanCar)), &req); err != nil {
			t.Fatal(err)
		}
		store := &meterListStore{listed: []domain.UserBooking{{Booking: domain.Booking{
			ID: "bk-1", UserID: "u1", TripType: service.TripPayAsYouGo, Details: req.Details,
			Status: domain.RideStatusRequested, FarePaise: 6000, FareEstimated: true,
		}}}}
		r := httptest.NewRequest(http.MethodGet, "/me/bookings", nil)
		r = r.WithContext(context.WithValue(r.Context(), userIDKey, "u1"))
		rec := httptest.NewRecorder()
		NewBookingHandler(service.NewBookingService(store, nil, nil, nil)).List(rec, r)
		if rec.Code != http.StatusOK {
			t.Fatalf("status %d: %s", rec.Code, rec.Body)
		}
		var out struct {
			Bookings []map[string]any `json:"bookings"`
		}
		if err := json.Unmarshal(rec.Body.Bytes(), &out); err != nil || len(out.Bookings) != 1 {
			t.Fatalf("body = %s (%v)", rec.Body, err)
		}
		b := out.Bookings[0]
		meter, _ := b["meter"].(map[string]any)
		if b["tripType"] != "payAsYouGo" || b["farePaise"] != 6000.0 || b["fareEstimated"] != true ||
			meter["minFarePaise"] != 6000.0 || meter["includedMinutes"] != 15.0 || meter["perMinutePaise"] != 200.0 {
			t.Errorf("booking = %v", b)
		}
		for _, key := range []string{"hours", "fareBreakdown", "bookedFarePaise"} {
			if _, has := b[key]; has {
				t.Errorf("booking has %q, want it left out", key)
			}
		}
	})
}
