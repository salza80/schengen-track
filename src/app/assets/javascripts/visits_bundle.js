// Visits bundle - loaded only on visits#index (trips/visits list view)
// Contains modal-based CRUD functionality for managing visits and visas

//= require planner_sticky_offsets
//= require modal_interactions
//= require visits_page_modals
//= require globe_interaction

//= require visit_form

document.addEventListener('DOMContentLoaded', function() {
  document.querySelectorAll('.trip-days-help').forEach(function(button) {
    bootstrap.Tooltip.getOrCreateInstance(button);
  });
});
