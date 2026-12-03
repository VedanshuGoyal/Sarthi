import '../../l10n/l10n.dart';
import 'dart:async';

import 'package:flutter/material.dart' show Material, TimeOfDay;
import 'package:flutter/widget_previews.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:sarthi_shared/sarthi_shared.dart';

import 'data/booking_repository.dart';
import 'data/cars_repository.dart';
import 'data/location_repository.dart';
import 'domain/car.dart';
import 'domain/car_type.dart';
import 'domain/driver_location.dart';
import 'domain/geo_point.dart';
import 'domain/hire_booking.dart';
import 'domain/my_booking.dart';
import 'domain/pickup_location.dart';
import 'domain/place_suggestion.dart';
import 'domain/transmission.dart';
import 'domain/trip_type.dart';
import 'ride_providers.dart';
import 'view/booking_details_screen.dart';
import 'view/multi_stop_planner_screen.dart';
import 'view/one_way_details_screen.dart';
import 'view/one_way_route_screen.dart';
import 'view/one_way_review_screen.dart';
import 'view/pickup_location_screen.dart';
import 'view/ride_details_screen.dart';
import 'view/trip_type_selector.dart';
import 'view/widgets/add_car_sheet.dart';
import 'view/widgets/cancel_ride_sheet.dart';
import 'view/widgets/end_trip_dialog.dart';
import 'view/widgets/car_selector_field.dart';
import 'view/widgets/fare_summary.dart';
import 'view/widgets/map_pin_card.dart';
import 'view/widgets/pay_as_you_go_summary.dart';
import 'view/widgets/receipt_card.dart';
import 'view/widgets/time_slot_picker.dart';
import 'view_model/booking_details_view_model.dart';
import 'view_model/multi_stop_planner_view_model.dart';
import 'view_model/my_bookings_view_model.dart';
import 'view_model/one_way_details_view_model.dart';
import 'view_model/one_way_review_view_model.dart';
import 'view_model/pickup_selection_view_model.dart';
import 'view_model/saved_cars_view_model.dart';
import 'view_model/trip_selection_view_model.dart';
import 'view_model/trip_start_view_model.dart';

/// Shared Sarthi theme applied to every ride-flow preview.
PreviewThemeData ridePreviewTheme() => PreviewThemeData(
  materialLight: SarthiTheme.light(),
  materialDark: SarthiTheme.dark(),
);

/// Wraps the selector in a Riverpod scope whose view model starts with
/// [initialType] selected, so each selection state can be previewed in
/// isolation without tapping through the UI.
Widget _seeded({TripType? initialType}) {
  return ProviderScope(
    overrides: [
      tripSelectionViewModelProvider.overrideWith(
        (ref) => TripSelectionViewModel(initialType: initialType),
      ),
    ],
    // Padding/alignment stand in for the landing screen's scaffold so the
    // embeddable selector has somewhere to lay out.
    child: const Padding(
      padding: EdgeInsets.all(24),
      child: Align(alignment: Alignment.topCenter, child: TripTypeSelector()),
    ),
  );
}

@Preview(
  localizations: previewLocalizations,
  name: 'Nothing selected',
  group: 'Trip chooser',
  theme: ridePreviewTheme,
)
Widget tripChooserUnselectedPreview() => _seeded();

@Preview(
  localizations: previewLocalizations,
  name: 'Round trip',
  group: 'Trip chooser',
  theme: ridePreviewTheme,
)
Widget tripChooserRoundTripPreview() =>
    _seeded(initialType: TripType.roundTrip);

@Preview(
  localizations: previewLocalizations,
  name: 'Multi-stop',
  group: 'Trip chooser',
  theme: ridePreviewTheme,
)
Widget tripChooserMultiStopPreview() =>
    _seeded(initialType: TripType.multiStop);

@Preview(
  localizations: previewLocalizations,
  name: 'One-way',
  group: 'Trip chooser',
  theme: ridePreviewTheme,
)
Widget tripChooserOneWayPreview() => _seeded(initialType: TripType.oneWay);

// --- Pickup step -----------------------------------------------------------

/// Stand-in repository so pickup previews render without any Ola/GPS call.
/// The previews seed the view model's state directly, so its methods are unused.
class _PreviewLocationRepository extends LocationRepository {
  _PreviewLocationRepository({this.recents = const [], this.current})
    : super(tokenProvider: _token);

  final List<PickupLocation> recents;

  /// The GPS fix to report; null keeps the fix pending forever, so a preview
  /// can show the "locating" state (and never touches the GPS plugin).
  final PickupLocation? current;

  static Future<String> _token() async => 'preview';

  @override
  Future<PickupLocation> currentLocation() {
    final current = this.current;
    return current == null
        ? Completer<PickupLocation>().future
        : Future.value(current);
  }

  @override
  Future<List<PickupLocation>> cachedRecents() async => recents;

  @override
  Future<List<PickupLocation>> recentPickups() async => recents;

  @override
  Future<List<PickupLocation>> rememberPickup(PickupLocation pickup) async =>
      recents;
}

const _sampleSuggestions = [
  PlaceSuggestion(
    placeId: 'p1',
    primaryText: 'Connaught Place',
    secondaryText: 'New Delhi, Delhi',
    address: 'Connaught Place, New Delhi, Delhi',
    point: GeoPoint(latitude: 28.6315, longitude: 77.2167),
  ),
  PlaceSuggestion(
    placeId: 'p2',
    primaryText: 'Rajiv Chowk Metro Station',
    secondaryText: 'Connaught Place, New Delhi',
    address: 'Rajiv Chowk Metro Station, Connaught Place, New Delhi',
    point: GeoPoint(latitude: 28.6328, longitude: 77.2197),
  ),
  PlaceSuggestion(
    placeId: 'p3',
    primaryText: 'Connaught Circus',
    secondaryText: 'Barakhamba Road, New Delhi',
    address: 'Connaught Circus, Barakhamba Road, New Delhi',
    point: GeoPoint(latitude: 28.6304, longitude: 77.2211),
  ),
];

/// Hosts [PickupLocationScreen] in a Riverpod scope whose view model starts in
/// the given state, so each state renders in isolation.
Widget _pickup({
  String query = '',
  List<PlaceSuggestion> suggestions = const [],
  List<PickupLocation> recents = const [],
}) {
  return ProviderScope(
    overrides: [
      locationRepositoryProvider.overrideWithValue(
        _PreviewLocationRepository(recents: recents),
      ),
      pickupSelectionViewModelProvider.overrideWith(
        (ref) => PickupSelectionViewModel(
          repository: ref.watch(locationRepositoryProvider),
          initialQuery: query,
          initialSuggestions: suggestions,
        ),
      ),
    ],
    child: const PickupLocationScreen(),
  );
}

const _sampleRecents = [
  PickupLocation(
    address: 'Home — Block C, Vasant Kunj, New Delhi',
    point: GeoPoint(latitude: 28.5245, longitude: 77.1588),
    placeId: 'r1',
  ),
  PickupLocation(
    address: 'Indira Gandhi International Airport, New Delhi',
    point: GeoPoint(latitude: 28.5562, longitude: 77.1000),
    placeId: 'r2',
  ),
];

@Preview(
  localizations: previewLocalizations,
  name: 'Empty',
  group: 'Pickup',
  theme: ridePreviewTheme,
)
Widget pickupEmptyPreview() => _pickup();

@Preview(
  localizations: previewLocalizations,
  name: 'Recent pickups',
  group: 'Pickup',
  theme: ridePreviewTheme,
)
Widget pickupRecentsPreview() => _pickup(recents: _sampleRecents);

@Preview(
  localizations: previewLocalizations,
  name: 'With results',
  group: 'Pickup',
  theme: ridePreviewTheme,
)
Widget pickupResultsPreview() =>
    _pickup(query: 'Connaught Place', suggestions: _sampleSuggestions);

// --- One-Way route step ----------------------------------------------------
// "From" pre-filled from GPS above the destination search.

/// Hosts [OneWayRouteScreen] with GPS reporting [current] (pending when null).
Widget _route({PickupLocation? current}) => ProviderScope(
  overrides: [
    locationRepositoryProvider.overrideWithValue(
      _PreviewLocationRepository(recents: _sampleRecents, current: current),
    ),
  ],
  child: const OneWayRouteScreen(),
);

@Preview(
  localizations: previewLocalizations,
  name: 'From current location',
  group: 'One-Way route',
  theme: ridePreviewTheme,
)
Widget routeLocatedPreview() => _route(
  current: const PickupLocation(
    address: 'Block C, Vasant Kunj, New Delhi',
    point: GeoPoint(latitude: 28.5245, longitude: 77.1588),
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Locating',
  group: 'One-Way route',
  theme: ridePreviewTheme,
)
Widget routeLocatingPreview() => _route();

// --- Map picker card -------------------------------------------------------
// The card that docks over the map. Previewed on its own (away from the
// platform map view) across the states the map step puts it through.

/// Bottom-aligns the card over a neutral backdrop, as it sits on the map.
Widget _pinCard(MapPinCard card) => ColoredBox(
  color: const Color(0xFFB0BEC5),
  child: Align(alignment: Alignment.bottomCenter, child: card),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Pin — resolved',
  group: 'Map picker',
  theme: ridePreviewTheme,
)
Widget mapPinResolvedPreview() => _pinCard(
  const MapPinCard(
    label: 'Connaught Place, New Delhi, Delhi',
    isMoving: false,
    isResolving: false,
    canConfirm: true,
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Pin — moving',
  group: 'Map picker',
  theme: ridePreviewTheme,
)
Widget mapPinMovingPreview() => _pinCard(
  const MapPinCard(
    label: '',
    isMoving: true,
    isResolving: false,
    canConfirm: false,
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Pin — resolving',
  group: 'Map picker',
  theme: ridePreviewTheme,
)
Widget mapPinResolvingPreview() => _pinCard(
  const MapPinCard(
    label: '28.6315, 77.2167',
    isMoving: false,
    isResolving: true,
    canConfirm: false,
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Pin — error',
  group: 'Map picker',
  theme: ridePreviewTheme,
)
Widget mapPinErrorPreview() => _pinCard(
  const MapPinCard(
    label: '28.6315, 77.2167',
    isMoving: false,
    isResolving: false,
    error: 'The maps service is unavailable right now. Please try again.',
    canConfirm: false,
  ),
);

// --- Saved cars ------------------------------------------------------------
// The customer's cars offered on every booking step's "which car?" dropdown.

const _carSedan = Car(
  id: 'c1',
  registration: 'DL01AB1234',
  type: CarType.sedan,
  transmission: Transmission.manual,
);

const _carSuv = Car(
  id: 'c2',
  registration: 'DL05MN0007',
  type: CarType.suv,
  transmission: Transmission.automatic,
);

const _carLuxury = Car(
  id: 'c3',
  registration: 'DL53LX9000',
  type: CarType.luxury,
  transmission: Transmission.automatic,
);

const _sampleCars = [_carSedan, _carSuv];

/// Seeds the shared saved-cars view model with a canned list so booking-step
/// previews render without a network call. The repository is never invoked —
/// the seeded state skips [SavedCarsViewModel.load].
Override _savedCars({List<Car> cars = _sampleCars}) =>
    savedCarsViewModelProvider.overrideWith(
      (ref) =>
          SavedCarsViewModel(repository: CarsRepository(), initialCars: cars),
    );

/// Seeds the customer's rides list — what the booking steps read to say
/// money is owed on earlier rides — with [rides] and no network.
Override _rides([List<MyBooking> rides = const []]) =>
    myBookingsViewModelProvider.overrideWith(
      (ref) => MyBookingsViewModel(
        repository: _PreviewBookingRepository(),
        initialBookings: rides,
      ),
    );

// --- Booking details step --------------------------------------------------
// The Round Trip "how long / when / which car" step. Each preview seeds the
// view model's state directly via a family override, so states render in
// isolation without tapping through the pickers.

const _bookingPickup = PickupLocation(
  address: 'Connaught Place, New Delhi, Delhi',
  point: GeoPoint(latitude: 28.6315, longitude: 77.2167),
  placeId: 'p1',
);

Widget _booking({
  HireMode mode = HireMode.byTheHour,
  int hours = 2,
  DateTime? scheduledAt,
  Car? car,
  List<Car> cars = _sampleCars,
  List<MyBooking> rides = const [],
}) {
  return ProviderScope(
    overrides: [
      _savedCars(cars: cars),
      _rides(rides),
      tripStartViewModelProvider.overrideWith(
        (ref) => TripStartViewModel(
          repository: _PreviewLocationRepository(),
          initialStart: _bookingPickup,
        ),
      ),
      bookingDetailsViewModelProvider.overrideWith(
        (ref) => BookingDetailsViewModel(
          initialMode: mode,
          initialHours: hours,
          initialScheduledAt: scheduledAt,
          initialCar: car,
        ),
      ),
    ],
    child: const BookingDetailsScreen(),
  );
}

@Preview(
  localizations: previewLocalizations,
  name: 'No saved cars',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingNoCarsPreview() => _booking(cars: const []);

@Preview(
  localizations: previewLocalizations,
  name: 'Empty',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingEmptyPreview() => _booking();

@Preview(
  localizations: previewLocalizations,
  name: 'Car chosen',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingCarChosenPreview() => _booking(hours: 4, car: _carSedan);

@Preview(
  localizations: previewLocalizations,
  name: 'Ready',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingReadyPreview() =>
    _booking(hours: 6, scheduledAt: DateTime(2026, 7, 18, 9, 30), car: _carSuv);

/// An unpaid cancellation fee doesn't stop the booking: a note says it's
/// added to this trip's payment.
@Preview(
  localizations: previewLocalizations,
  name: 'Ready — earlier ride unpaid',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingWithDuesPreview() => _booking(
  hours: 6,
  scheduledAt: DateTime(2026, 7, 18, 9, 30),
  car: _carSuv,
  rides: [
    _ride(
      status: BookingStatus.cancelled,
      cancellationFeePaise: pickupCancellationFeePaise,
      paymentStatus: RidePaymentStatus.due,
    ),
  ],
);

/// The switch on "Pay as you go", no car yet: no hours picker, the standard
/// rate, "From ₹60" above the button.
@Preview(
  localizations: previewLocalizations,
  name: 'Pay as you go',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingPayAsYouGoPreview() => _booking(mode: HireMode.payAsYouGo);

/// A luxury car picked: ₹3 a minute, ready to book.
@Preview(
  localizations: previewLocalizations,
  name: 'Pay as you go — luxury car',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget bookingPayAsYouGoLuxuryPreview() => _booking(
  mode: HireMode.payAsYouGo,
  scheduledAt: DateTime(2026, 7, 18, 9, 30),
  car: _carLuxury,
  cars: const [_carSedan, _carLuxury],
);

// --- Multi-Stop planner ----------------------------------------------------
// The "write the driver's day" step. Each preview seeds the view model's stop
// drafts directly via a family override, so states render in isolation.

Widget _planner({DateTime? scheduledAt, List<StopDraft>? stops, Car? car}) {
  return ProviderScope(
    overrides: [
      _rides(),
      _savedCars(),
      multiStopPlannerViewModelProvider.overrideWith(
        (ref, start) => MultiStopPlannerViewModel(
          start: start,
          initialScheduledAt: scheduledAt ?? DateTime(2026, 7, 18, 9, 0),
          initialStops: stops,
          initialCar: car,
        ),
      ),
    ],
    child: const MultiStopPlannerScreen(start: _bookingPickup),
  );
}

const _plannerStopOne = StopDraft(
  id: 0,
  location: PickupLocation(
    address: 'Apollo Pharmacy, Lajpat Nagar, New Delhi',
    point: GeoPoint(latitude: 28.5677, longitude: 77.2433),
    placeId: 's1',
  ),
  task: 'Collect the prescription refill under the name Sharma.',
);

const _plannerStopTwo = StopDraft(
  id: 1,
  location: PickupLocation(
    address: 'Passport Seva Kendra, Bhikaji Cama Place, New Delhi',
    point: GeoPoint(latitude: 28.5679, longitude: 77.1859),
    placeId: 's2',
  ),
  task: 'Drop the signed forms at counter 4.',
);

@Preview(
  localizations: previewLocalizations,
  name: 'One empty stop',
  group: 'Multi-Stop planner',
  theme: ridePreviewTheme,
)
Widget plannerEmptyPreview() => _planner();

@Preview(
  localizations: previewLocalizations,
  name: 'Half planned',
  group: 'Multi-Stop planner',
  theme: ridePreviewTheme,
)
Widget plannerHalfPlannedPreview() => _planner(
  stops: [
    StopDraft(
      id: 0,
      location: _plannerStopOne.location,
      task: _plannerStopOne.task,
      departBy: DateTime(2026, 7, 18, 10, 30),
    ),
    _plannerStopTwo,
  ],
);

@Preview(
  localizations: previewLocalizations,
  name: 'Ready',
  group: 'Multi-Stop planner',
  theme: ridePreviewTheme,
)
Widget plannerReadyPreview() => _planner(
  car: _carSedan,
  stops: [
    StopDraft(
      id: 0,
      location: _plannerStopOne.location,
      task: _plannerStopOne.task,
      departBy: DateTime(2026, 7, 18, 10, 30),
    ),
    StopDraft(
      id: 1,
      location: _plannerStopTwo.location,
      task: _plannerStopTwo.task,
      departBy: DateTime(2026, 7, 18, 12, 15),
    ),
  ],
);

@Preview(
  localizations: previewLocalizations,
  name: 'Time conflict',
  group: 'Multi-Stop planner',
  theme: ridePreviewTheme,
)
Widget plannerTimeConflictPreview() => _planner(
  stops: [
    StopDraft(
      id: 0,
      location: _plannerStopOne.location,
      task: _plannerStopOne.task,
      departBy: DateTime(2026, 7, 18, 12, 0),
    ),
    // Leaves stop 2 before leaving stop 1 — the planner flags the ordering.
    StopDraft(
      id: 1,
      location: _plannerStopTwo.location,
      task: _plannerStopTwo.task,
      departBy: DateTime(2026, 7, 18, 10, 0),
    ),
  ],
);

// --- One-Way details -------------------------------------------------------
// The One-Way "when / which car" step. Each preview seeds the view model's
// state directly via a family override, so states render in isolation.

const _oneWayDestination = PickupLocation(
  address: 'Indira Gandhi International Airport, New Delhi',
  point: GeoPoint(latitude: 28.5562, longitude: 77.1000),
  placeId: 'r2',
);

Widget _oneWay({DateTime? scheduledAt, Car? car}) {
  return ProviderScope(
    overrides: [
      _savedCars(),
      oneWayDetailsViewModelProvider.overrideWith(
        (ref, route) => OneWayDetailsViewModel(
          route: route,
          initialScheduledAt: scheduledAt,
          initialCar: car,
        ),
      ),
    ],
    child: OneWayDetailsScreen(
      start: _bookingPickup,
      destination: _oneWayDestination,
    ),
  );
}

@Preview(
  localizations: previewLocalizations,
  name: 'Awaiting a car',
  group: 'One-Way details',
  theme: ridePreviewTheme,
)
Widget oneWayAwaitingCarPreview() => _oneWay();

@Preview(
  localizations: previewLocalizations,
  name: 'Ready',
  group: 'One-Way details',
  theme: ridePreviewTheme,
)
Widget oneWayReadyPreview() =>
    _oneWay(scheduledAt: DateTime(2026, 7, 20, 9, 30), car: _carSedan);

// --- One-Way review --------------------------------------------------------
// The One-Way "estimated trip time" step that follows the details form. The
// draft is fixed; each preview seeds the estimate's state via a family
// override: checking (a request that never resolves), known (a seeded
// duration, no request), or failed (a request that rejects).

Widget _oneWayReview({Duration? travelTime, LocationRepository? repository}) {
  return ProviderScope(
    overrides: [
      _rides(),
      oneWayReviewViewModelProvider.overrideWith(
        (ref, draft) => OneWayReviewViewModel(
          draft: draft,
          repository: repository,
          initialTravelTime: travelTime,
        ),
      ),
    ],
    child: OneWayReviewScreen(
      draft: (
        start: _bookingPickup,
        destination: _oneWayDestination,
        scheduledAt: DateTime(2026, 7, 20, 9, 30),
        car: _carSedan,
      ),
    ),
  );
}

/// A repository whose drive-time request either rejects (the review screen's
/// retry state) or never resolves (its checking state), without a network.
class _CannedEtaRepository extends LocationRepository {
  _CannedEtaRepository({required this.fail}) : super(tokenProvider: _noToken);

  /// True to fail the request; false to leave it pending forever.
  final bool fail;

  static Future<String> _noToken() async => 'preview';

  @override
  Future<Duration> travelTime({
    required GeoPoint start,
    required GeoPoint destination,
    DateTime? departureAt,
  }) {
    if (fail) return Future.error(const LocationException('preview'));
    return Completer<Duration>().future;
  }
}

@Preview(
  localizations: previewLocalizations,
  name: 'Checking',
  group: 'One-Way review',
  theme: ridePreviewTheme,
)
Widget oneWayReviewCheckingPreview() =>
    _oneWayReview(repository: _CannedEtaRepository(fail: false));

@Preview(
  localizations: previewLocalizations,
  name: 'Drive time known',
  group: 'One-Way review',
  theme: ridePreviewTheme,
)
Widget oneWayReviewKnownPreview() =>
    _oneWayReview(travelTime: const Duration(hours: 1, minutes: 25));

@Preview(
  localizations: previewLocalizations,
  name: 'Estimate failed',
  group: 'One-Way review',
  theme: ridePreviewTheme,
)
Widget oneWayReviewFailedPreview() =>
    _oneWayReview(repository: _CannedEtaRepository(fail: true));

// --- Time slot picker ------------------------------------------------------
// The quarter-hour start-time sheet, as the booking screens open it.

/// Preview seam: slot taps go nowhere outside a live sheet.
void ignoreSlot(TimeOfDay slot) {}

@Preview(
  localizations: previewLocalizations,
  name: 'Time slots',
  group: 'Booking details',
  theme: ridePreviewTheme,
)
Widget timeSlotPickerPreview() => const Align(
  alignment: Alignment.bottomCenter,
  child: Material(
    child: TimeSlotPicker(
      selected: TimeOfDay(hour: 9, minute: 30),
      onSelected: ignoreSlot,
    ),
  ),
);

// --- Fare summary ----------------------------------------------------------
// The estimated-fare readout from the booking step's bottom bar, on its own.

/// Frames the summary as it sits in the action bar: full-width over a surface.
Widget _fare(FareSummary summary) => Padding(
  padding: const EdgeInsets.all(24),
  child: Align(alignment: Alignment.topCenter, child: summary),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Preview (no car)',
  group: 'Fare summary',
  theme: ridePreviewTheme,
)
Widget farePreviewApproximate() =>
    _fare(const FareSummary(fare: 340, hours: 3, approximate: true));

@Preview(
  localizations: previewLocalizations,
  name: 'Standard',
  group: 'Fare summary',
  theme: ridePreviewTheme,
)
Widget fareStandardPreview() => _fare(const FareSummary(fare: 340, hours: 3));

@Preview(
  localizations: previewLocalizations,
  name: 'Luxury',
  group: 'Fare summary',
  theme: ridePreviewTheme,
)
Widget fareLuxuryPreview() => _fare(const FareSummary(fare: 440, hours: 3));

/// The readout that takes the fare summary's place for "Pay as you go".
@Preview(
  localizations: previewLocalizations,
  name: 'Pay as you go',
  group: 'Fare summary',
  theme: ridePreviewTheme,
)
Widget farePayAsYouGoPreview() => Padding(
  padding: const EdgeInsets.all(24),
  child: Align(
    alignment: Alignment.topCenter,
    child: const PayAsYouGoSummary(
      minFare: 60,
      includedMinutes: 15,
      perMinute: 2,
    ),
  ),
);

// --- Car selector ----------------------------------------------------------
// The saved-car dropdown the booking steps share, across its states.

/// Preview seams: picks/taps go nowhere outside a live booking step.
void ignoreCar(Car car) {}
void ignoreTap() {}

/// Frames the field as it sits in a "Which car?" section.
Widget _carSelector({
  List<Car> cars = _sampleCars,
  Car? selected,
  bool isLoading = false,
  bool loadFailed = false,
}) => Padding(
  padding: const EdgeInsets.all(24),
  child: Align(
    alignment: Alignment.topCenter,
    child: CarSelectorField(
      cars: cars,
      selected: selected,
      isLoading: isLoading,
      loadFailed: loadFailed,
      onSelected: ignoreCar,
      onAddCar: ignoreTap,
      onRetry: ignoreTap,
    ),
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Loading',
  group: 'Car selector',
  theme: ridePreviewTheme,
)
Widget carSelectorLoadingPreview() => _carSelector(isLoading: true);

@Preview(
  localizations: previewLocalizations,
  name: 'Load failed',
  group: 'Car selector',
  theme: ridePreviewTheme,
)
Widget carSelectorFailedPreview() => _carSelector(loadFailed: true);

@Preview(
  localizations: previewLocalizations,
  name: 'No cars yet',
  group: 'Car selector',
  theme: ridePreviewTheme,
)
Widget carSelectorEmptyPreview() => _carSelector(cars: const []);

@Preview(
  localizations: previewLocalizations,
  name: 'Car picked',
  group: 'Car selector',
  theme: ridePreviewTheme,
)
Widget carSelectorPickedPreview() => _carSelector(selected: _carSedan);

// --- Add-car sheet ---------------------------------------------------------
// The "add a car" form, as the car selector opens it. The saved-cars view
// model is seeded so the sheet renders without a network; saving from a
// preview would hit the stub repository and simply fail.

@Preview(
  localizations: previewLocalizations,
  name: 'Add a car',
  group: 'Car selector',
  theme: ridePreviewTheme,
)
Widget addCarSheetPreview() => ProviderScope(
  overrides: [_savedCars()],
  child: const Align(
    alignment: Alignment.bottomCenter,
    child: Material(child: AddCarSheet()),
  ),
);

// --- Ride details ------------------------------------------------------------
// One booked ride across its life, as Activity opens it. The bookings list is
// seeded with the ride and the repository answers the live-location poll
// with a canned fix, so nothing touches the network.

/// Answers the details screen's driver-location poll with a fix ~1.8 km from
/// the pickup; every other call is unused in previews.
class _PreviewBookingRepository extends BookingRepository {
  @override
  Future<DriverLocation?> driverLocation(String id) async => DriverLocation(
    point: const GeoPoint(latitude: 28.6450, longitude: 77.2260),
    heading: 200,
    updatedAt: DateTime.now().subtract(const Duration(seconds: 8)),
  );
}

MyBooking _ride({
  required BookingStatus status,
  bool driver = true,
  String? otp,
  DateTime? scheduledAt,
  RideRating? myRating,
  String? cancelReason,
  int farePaise = 64000,
  int cancellationFeePaise = 0,
  int? bookedFarePaise,
  int carriedPaise = 0,
  RidePaymentStatus paymentStatus = RidePaymentStatus.none,
  String id = 'preview-ride',
  Duration? took,
}) {
  final at = scheduledAt ?? DateTime.now().add(const Duration(days: 1));
  final started =
      status == BookingStatus.inProgress || status == BookingStatus.completed;
  // Cancelled with a fee: the driver had reached the pickup.
  final arrived =
      started ||
      status == BookingStatus.arrived ||
      (status == BookingStatus.cancelled && cancellationFeePaise > 0);
  return MyBooking(
    id: id,
    tripType: TripType.multiStop,
    status: status,
    scheduledAt: at,
    pickupAddress: _bookingPickup.address,
    pickupPoint: _bookingPickup.point,
    stopCount: 2,
    stops: [
      BookingStop(
        address: _plannerStopOne.location!.address,
        task: _plannerStopOne.task,
        departBy: at.add(const Duration(hours: 1)),
      ),
      BookingStop(
        address: _plannerStopTwo.location!.address,
        task: _plannerStopTwo.task,
        departBy: at.add(const Duration(hours: 2)),
      ),
    ],
    estimatedMinutes: 150,
    endsAt: at.add(const Duration(minutes: 150)),
    farePaise: farePaise,
    fareEstimated: status != BookingStatus.completed,
    carRegistration: 'DL01AB1234',
    carType: CarType.sedan,
    transmission: Transmission.manual,
    driverName: driver ? 'Ravi Kumar' : null,
    driverPhone: driver ? '+919800000001' : null,
    driverRating: driver ? 4.7 : null,
    driverRatingCount: driver ? 12 : 0,
    startOtp: otp,
    createdAt: at.subtract(const Duration(days: 1)),
    acceptedAt: driver ? at.subtract(const Duration(hours: 20)) : null,
    arrivedAt: arrived ? at.subtract(const Duration(minutes: 5)) : null,
    startedAt: started ? at.add(const Duration(minutes: 2)) : null,
    completedAt: status == BookingStatus.completed
        ? at.add(
            const Duration(minutes: 2) +
                (took ?? const Duration(hours: 2, minutes: 38)),
          )
        : null,
    cancelledAt: status == BookingStatus.cancelled
        ? at.subtract(const Duration(hours: 3))
        : null,
    cancelledBy: status == BookingStatus.cancelled ? 'customer' : null,
    cancelReason: cancelReason,
    myRating: myRating,
    cancellationFeePaise: cancellationFeePaise,
    bookedFarePaise: bookedFarePaise,
    carriedPaise: carriedPaise,
    paymentStatus: paymentStatus,
  );
}

/// A pay-as-you-go ride at [status]: booked at ₹60 for 15 minutes, then
/// [perMinutePaise] a minute. In progress it started [ran] ago; completed it
/// took [ran], with [nightPaise] for the night.
MyBooking _meteredRide({
  required BookingStatus status,
  Duration ran = const Duration(minutes: 47),
  int perMinutePaise = 200,
  int nightPaise = 0,
  RidePaymentStatus paymentStatus = RidePaymentStatus.none,
  RidePayment? payment,
}) {
  final now = DateTime.now();
  final done = status == BookingStatus.completed;
  final started = status == BookingStatus.inProgress || done;
  // A finished trip was yesterday's; one on the road started [ran] ago.
  final startedAt = done
      ? now.subtract(const Duration(days: 1))
      : now.subtract(ran);
  final at = started
      ? startedAt.subtract(const Duration(minutes: 2))
      : now.add(const Duration(days: 1));
  final rate = RideMeter(
    minFarePaise: 6000,
    includedMinutes: 15,
    perMinutePaise: perMinutePaise,
  );
  final timePaise = rate.farePaiseFor(ran.inMinutes) - rate.minFarePaise;
  return MyBooking(
    id: 'preview-metered',
    tripType: TripType.payAsYouGo,
    status: status,
    scheduledAt: at,
    pickupAddress: _bookingPickup.address,
    pickupPoint: _bookingPickup.point,
    // The two hours the server holds for it; never shown.
    endsAt: at.add(const Duration(hours: 2)),
    farePaise: done
        ? rate.minFarePaise + timePaise + nightPaise
        : rate.minFarePaise,
    fareEstimated: !done,
    carRegistration: 'DL01AB1234',
    carType: CarType.sedan,
    transmission: Transmission.manual,
    driverName: 'Ravi Kumar',
    driverPhone: '+919800000001',
    driverRating: 4.7,
    driverRatingCount: 12,
    startOtp: status == BookingStatus.accepted ? '4821' : null,
    createdAt: at.subtract(const Duration(days: 1)),
    acceptedAt: at.subtract(const Duration(hours: 20)),
    arrivedAt: started ? at.subtract(const Duration(minutes: 5)) : null,
    startedAt: started ? startedAt : null,
    completedAt: done ? startedAt.add(ran) : null,
    paymentStatus: paymentStatus,
    paidAt: payment?.paidAt,
    payment: payment,
    meter: done
        ? RideMeter(
            minFarePaise: rate.minFarePaise,
            includedMinutes: rate.includedMinutes,
            perMinutePaise: rate.perMinutePaise,
            minutes: ran.inMinutes,
            timePaise: timePaise,
            nightPaise: nightPaise,
          )
        : rate,
  );
}

/// [others] are the customer's other rides in the list, for what [ride]
/// carries from them.
Widget _rideDetails(MyBooking ride, {List<MyBooking> others = const []}) {
  final repository = _PreviewBookingRepository();
  return ProviderScope(
    overrides: [
      bookingRepositoryProvider.overrideWithValue(repository),
      myBookingsViewModelProvider.overrideWith(
        (ref) => MyBookingsViewModel(
          repository: repository,
          initialBookings: [ride, ...others],
        ),
      ),
    ],
    child: RideDetailsScreen(bookingId: ride.id),
  );
}

@Preview(
  localizations: previewLocalizations,
  name: 'Finding a driver',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsRequestedPreview() =>
    _rideDetails(_ride(status: BookingStatus.requested, driver: false));

@Preview(
  localizations: previewLocalizations,
  name: 'Driver assigned',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsAcceptedPreview() =>
    _rideDetails(_ride(status: BookingStatus.accepted, otp: '4821'));

@Preview(
  localizations: previewLocalizations,
  name: 'On trip (tracking)',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsInProgressPreview() => _rideDetails(
  _ride(
    status: BookingStatus.inProgress,
    scheduledAt: DateTime.now().subtract(const Duration(minutes: 20)),
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Completed — rate',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsUnratedPreview() => _rideDetails(
  _ride(
    status: BookingStatus.completed,
    scheduledAt: DateTime.now().subtract(const Duration(hours: 4)),
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Completed — rated',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsRatedPreview() => _rideDetails(
  _ride(
    status: BookingStatus.completed,
    scheduledAt: DateTime.now().subtract(const Duration(days: 2)),
    myRating: const RideRating(stars: 4, note: 'Careful driver, on time.'),
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Cancelled',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsCancelledPreview() => _rideDetails(
  _ride(status: BookingStatus.cancelled, cancelReason: 'Plans changed'),
);

/// Ended an hour in, booked for longer: charged for the time used.
@Preview(
  localizations: previewLocalizations,
  name: 'Ended early — pay',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsEndedEarlyPreview() => _rideDetails(
  _ride(
    status: BookingStatus.completed,
    scheduledAt: DateTime.now().subtract(const Duration(hours: 2)),
    farePaise: 24000,
    bookedFarePaise: 64000,
    paymentStatus: RidePaymentStatus.due,
  ),
);

/// Booked for 3 h (2 h 30 min, rounded up), on the road for 3 h 20 min:
/// past the booked time and the grace.
@Preview(
  localizations: previewLocalizations,
  name: 'On trip — past booked time',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsPastBookedTimePreview() => _rideDetails(
  _ride(
    status: BookingStatus.inProgress,
    scheduledAt: DateTime.now().subtract(const Duration(hours: 3, minutes: 22)),
  ),
);

/// Ran 3 h 40 min on a 3 h booking: charged for 4 h, more than booked.
@Preview(
  localizations: previewLocalizations,
  name: 'Ran past booked time — pay',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsRanOverPreview() => _rideDetails(
  _ride(
    status: BookingStatus.completed,
    scheduledAt: DateTime.now().subtract(const Duration(hours: 5)),
    farePaise: 96000,
    bookedFarePaise: 64000,
    took: const Duration(hours: 3, minutes: 40),
    paymentStatus: RidePaymentStatus.due,
  ),
);

/// Pay as you go, booked: the rate where a fare would be, no hours.
@Preview(
  localizations: previewLocalizations,
  name: 'Pay as you go — driver assigned',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsPayAsYouGoAcceptedPreview() =>
    _rideDetails(_meteredRide(status: BookingStatus.accepted));

/// Pay as you go, 47 minutes in: the minutes and the amount so far.
@Preview(
  localizations: previewLocalizations,
  name: 'Pay as you go — on trip',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsPayAsYouGoOnTripPreview() =>
    _rideDetails(_meteredRide(status: BookingStatus.inProgress));

/// Pay as you go, done after 47 minutes: ₹60 + 32 × ₹2, listed under the
/// fare until it's paid.
@Preview(
  localizations: previewLocalizations,
  name: 'Pay as you go — pay',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsPayAsYouGoDuePreview() => _rideDetails(
  _meteredRide(
    status: BookingStatus.completed,
    paymentStatus: RidePaymentStatus.due,
  ),
);

/// A trip due for payment that also collects an unpaid cancellation fee.
@Preview(
  localizations: previewLocalizations,
  name: 'Pay — includes another ride',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsPayWithDuesPreview() => _rideDetails(
  _ride(
    status: BookingStatus.completed,
    scheduledAt: DateTime.now().subtract(const Duration(hours: 4)),
    carriedPaise: pickupCancellationFeePaise,
    paymentStatus: RidePaymentStatus.due,
  ),
  others: [
    _ride(
      id: 'preview-fee',
      status: BookingStatus.cancelled,
      scheduledAt: DateTime.now().subtract(const Duration(days: 3)),
      cancellationFeePaise: pickupCancellationFeePaise,
      carriedPaise: 64000,
      paymentStatus: RidePaymentStatus.due,
    ),
  ],
);

/// An upcoming ride that will collect an earlier ride's unpaid fee.
@Preview(
  localizations: previewLocalizations,
  name: 'Driver assigned — earlier ride unpaid',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsAcceptedWithDuesPreview() => _rideDetails(
  _ride(
    status: BookingStatus.accepted,
    otp: '4821',
    carriedPaise: pickupCancellationFeePaise,
  ),
  others: [
    _ride(
      id: 'preview-fee',
      status: BookingStatus.cancelled,
      scheduledAt: DateTime.now().subtract(const Duration(days: 3)),
      cancellationFeePaise: pickupCancellationFeePaise,
      paymentStatus: RidePaymentStatus.due,
    ),
  ],
);

@Preview(
  localizations: previewLocalizations,
  name: 'Cancelled — fee due',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget rideDetailsCancelledFeeDuePreview() => _rideDetails(
  _ride(
    status: BookingStatus.cancelled,
    cancelReason: 'Plans changed',
    cancellationFeePaise: pickupCancellationFeePaise,
    paymentStatus: RidePaymentStatus.due,
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Cancel sheet — at pickup',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget cancelRideSheetFeePreview() => Align(
  alignment: Alignment.bottomCenter,
  child: Material(
    child: CancelRideSheet(
      booking: _ride(
        status: BookingStatus.arrived,
        otp: '4821',
        cancellationFeePaise: pickupCancellationFeePaise,
      ),
      feePaise: pickupCancellationFeePaise,
    ),
  ),
);

@Preview(
  localizations: previewLocalizations,
  name: 'End trip dialog',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget endTripDialogPreview() => Center(
  child: EndTripDialog(booking: _ride(status: BookingStatus.inProgress)),
);

/// A pay-as-you-go trip's dialog: its rate, no overtime line.
@Preview(
  localizations: previewLocalizations,
  name: 'End trip dialog — pay as you go',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget endTripDialogPayAsYouGoPreview() => Center(
  child: EndTripDialog(booking: _meteredRide(status: BookingStatus.inProgress)),
);

@Preview(
  localizations: previewLocalizations,
  name: 'Cancel sheet',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget cancelRideSheetPreview() => Align(
  alignment: Alignment.bottomCenter,
  child: Material(
    child: CancelRideSheet(
      booking: _ride(status: BookingStatus.accepted, otp: '4821'),
    ),
  ),
);

/// A paid Round Trip that ran past 22:00: base fare plus night surcharge,
/// paid by UPI.
@Preview(
  localizations: previewLocalizations,
  name: 'Receipt',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget receiptCardPreview() => Padding(
  padding: const EdgeInsets.all(Skyline.s16),
  child: ReceiptCard(
    booking: MyBooking(
      id: 'preview-paid',
      tripType: TripType.roundTrip,
      status: BookingStatus.completed,
      scheduledAt: DateTime.now().subtract(const Duration(days: 1)),
      pickupAddress: _bookingPickup.address,
      hours: 3,
      farePaise: 46200,
      paymentStatus: RidePaymentStatus.paid,
      paidAt: DateTime.now().subtract(const Duration(hours: 20)),
      payment: RidePayment(
        mode: 'UPI_INTENT',
        utr: '412345678901',
        merchantOrderId: 'MOJUD_3f1c9a2b7d8e4f60a1b2c3d4e5f60718_m3k9x2',
        paidAt: DateTime.now().subtract(const Duration(hours: 20)),
      ),
      fareBreakdown: const FareBreakdown(basePaise: 34000, nightPaise: 12200),
    ),
  ),
);

/// A paid pay-as-you-go trip in a luxury car, an hour into the night: the
/// first 15 minutes, the extra time and the night charge add up to the fare.
@Preview(
  localizations: previewLocalizations,
  name: 'Receipt — pay as you go',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget receiptPayAsYouGoPreview() => Padding(
  padding: const EdgeInsets.all(Skyline.s16),
  child: ReceiptCard(
    booking: _meteredRide(
      status: BookingStatus.completed,
      ran: const Duration(minutes: 60),
      perMinutePaise: 300,
      nightPaise: 7400,
      paymentStatus: RidePaymentStatus.paid,
      payment: RidePayment(
        mode: 'UPI_INTENT',
        utr: '412345678901',
        merchantOrderId: 'MOJUD_3f1c9a2b7d8e4f60a1b2c3d4e5f60718_m3k9x2',
        paidAt: DateTime.now().subtract(const Duration(hours: 20)),
      ),
    ),
  ),
);

/// A ride cancelled at the pickup, its fee paid by UPI.
@Preview(
  localizations: previewLocalizations,
  name: 'Receipt — cancellation fee',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget receiptCancellationFeePreview() => Padding(
  padding: const EdgeInsets.all(Skyline.s16),
  child: ReceiptCard(
    booking: _ride(
      status: BookingStatus.cancelled,
      cancellationFeePaise: pickupCancellationFeePaise,
      paymentStatus: RidePaymentStatus.paid,
    ),
  ),
);

/// A Round Trip whose UPI payment also cleared an earlier cancellation fee:
/// one payment, two lines.
@Preview(
  localizations: previewLocalizations,
  name: 'Receipt — paid together',
  group: 'Ride details',
  theme: ridePreviewTheme,
)
Widget receiptPaidTogetherPreview() {
  final paidAt = DateTime.now().subtract(const Duration(hours: 20));
  return Padding(
    padding: const EdgeInsets.all(Skyline.s16),
    child: ReceiptCard(
      booking: MyBooking(
        id: 'preview-paid',
        tripType: TripType.roundTrip,
        status: BookingStatus.completed,
        scheduledAt: DateTime.now().subtract(const Duration(days: 1)),
        pickupAddress: _bookingPickup.address,
        hours: 2,
        farePaise: 24000,
        paymentStatus: RidePaymentStatus.paid,
        paidAt: paidAt,
        payment: RidePayment(
          mode: 'UPI_INTENT',
          utr: '412345678901',
          merchantOrderId: 'MOJUD_3f1c9a2b7d8e4f60a1b2c3d4e5f60718_m3k9x2',
          paidAt: paidAt,
          totalPaise: 29000,
          lines: const [
            PaymentLine(
              bookingId: 'preview-fee',
              kind: PaymentLineKind.cancellationFee,
              label: 'Cancellation fee · Sun 15 Nov',
              amountPaise: 5000,
            ),
            PaymentLine(
              bookingId: 'preview-paid',
              kind: PaymentLineKind.ride,
              label: 'Round trip · Tue 17 Nov',
              amountPaise: 24000,
            ),
          ],
        ),
      ),
    ),
  );
}
