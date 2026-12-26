/// Documents every driver applying in the app must give, by catalogue code.
const driverDocumentCodes = ['national_id', 'driving_licence'];
const vehicleDocumentCodes = ['vehicle_registration', 'insurance_certificate'];
const applicationDocumentCodes = [
  ...driverDocumentCodes,
  ...vehicleDocumentCodes,
];

/// Whether a driver has finished applying and may enter the app.
///
/// The drivers row is created before the documents upload, so the row alone
/// does not mean the application was finished. Drivers staff have already
/// decided on, and drivers a fleet owner manages, are let through.
bool isApplicationComplete({
  required String? verificationStatus,
  required bool inFleet,
  required Set<String> documentCodes,
}) {
  if (verificationStatus != null && verificationStatus != 'pending') {
    return true;
  }
  return inFleet || documentCodes.containsAll(applicationDocumentCodes);
}

/// Whether a driver may still change the details they applied with.
///
/// Only until staff approve them, and again after a rejection. A fleet
/// owner looks after the details of the drivers in their fleet.
bool canEditApplication({
  required String? verificationStatus,
  required bool inFleet,
}) => !inFleet && isEditableStatus(verificationStatus);

/// Whether a driver or vehicle with this status is still open to changes.
bool isEditableStatus(String? status) =>
    status == null || status == 'pending' || status == 'rejected';
