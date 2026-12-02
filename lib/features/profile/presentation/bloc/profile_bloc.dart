import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:equatable/equatable.dart';

import 'package:sitepulse_engineer/core/storage/session_store.dart';

part 'profile_event.dart';
part 'profile_state.dart';

class ProfileBloc extends Bloc<ProfileEvent, ProfileState> {
  ProfileBloc() : super(ProfileInitial()) {
    on<ProfileLogoutRequested>(_onProfileLogoutRequested);
  }

  Future<void> _onProfileLogoutRequested(
      ProfileLogoutRequested event, Emitter<ProfileState> emit) async {
    await SessionStore.logout();
    // Do not clear offline cache or queues here so MPIN login can restore them
    emit(ProfileLogoutSuccess());
  }
}
