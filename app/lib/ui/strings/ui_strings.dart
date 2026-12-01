// User-visible strings of the new UI, in pt-BR. Widgets never hard-code
// copy. English identifiers, pt-BR values, no em dashes.
// See docs/ui/UI_SPEC.md 7 (wireframes) and AGENTS.md 5.
/// Copy deck for the new UI.
class UiStrings {
  /// Private constructor: this class only holds string constants.
  const UiStrings._();

  // Navigation and shell.

  /// Início tab.
  static const String navHome = 'Início';

  /// Linhas tab.
  static const String navLines = 'Linhas';

  /// Ajustes tab.
  static const String navSettings = 'Ajustes';

  /// App wordmark shown on Início.
  static const String wordmark = 'pontual';

  /// App tagline (UI_SPEC 14), shown on Sobre.
  static const String tagline = 'Ônibus na hora.';

  /// Offline banner.
  static const String offlineBanner = 'Sem conexão. Mostrando dados salvos.';

  /// Generic back action, for screen readers.
  static const String back = 'Voltar';

  /// Close action.
  static const String close = 'Fechar';

  /// Retry action.
  static const String retry = 'Tentar de novo';

  /// Cancel action.
  static const String cancel = 'Cancelar';

  /// Confirm action.
  static const String ok = 'Entendi';

  // Certainty.

  /// Live certainty label.
  static const String certaintyLive = 'Ao vivo';

  /// Predicted certainty label.
  static const String certaintyPredicted = 'Previsão';

  /// Scheduled certainty label.
  static const String certaintyScheduled = 'Horário';

  /// Stale certainty label.
  static const String certaintyStale = 'Sem sinal';

  /// Info affordance on every non-live certainty.
  static const String certaintyHow = 'Como calculamos isso?';

  /// Explanation for a scheduled value.
  static const String certaintyHowScheduled =
      'Horário da tabela da linha, não uma posição medida. O ônibus pode '
      'estar atrasado.';

  /// Explanation for a stale value.
  static const String certaintyHowStale =
      'O ônibus parou de enviar posição. O tempo é a idade da última posição.';

  /// Explanation for a predicted value.
  static const String certaintyHowPredicted =
      'Estimativa com posições recentes e o ritmo normal desta linha. Não '
      'é garantia.';

  // Home.

  /// Greeting in the morning.
  static const String greetingMorning = 'Bom dia';

  /// Greeting in the afternoon.
  static const String greetingAfternoon = 'Boa tarde';

  /// Greeting at night.
  static const String greetingEvening = 'Boa noite';

  /// Fixed subtitle under the greeting.
  static const String homeSubtitle = 'Acompanhe seus ônibus.';

  /// Search field hint.
  static const String searchHint = 'Buscar linha ou bairro';

  /// Shortcuts section header.
  static const String homeShortcuts = 'Seus atalhos';

  /// Next-buses feed header (UI_SPEC 13.3).
  static const String saindoAgora = 'Partindo agora';

  /// Add shortcut card label.
  static const String addShortcut = 'Adicionar';

  /// Live now section header.
  static const String homeLiveNow = 'Ao vivo agora';

  /// Link to the full live list.
  static const String homeLiveAll = 'Ver todas ao vivo';

  /// Recents section header.
  static const String homeRecents = 'Recentes';

  /// Clear recents action.
  static const String homeRecentsClear = 'Limpar';

  /// All lines link row.
  static const String homeAllLines = 'Todas as linhas';

  /// Trailing action of the all lines row.
  static const String homeAllLinesGo = 'Ver';

  /// Empty state when nothing is sharing.
  static const String homeNoLive = 'Nenhum ônibus ao vivo agora.';

  /// Sharing hint under the empty state.
  static const String homeNoLiveHint =
      'Está no ônibus? Toque em "Estou no ônibus" para mostrar a posição.';

  /// Empty state action to the timetables.
  static const String seeTimetable = 'Ver horários';

  /// Live summary chip, for example "3 ao vivo".
  static const String liveCount = 'ao vivo';

  /// Riders aboard one bus, for example "2 a bordo". The server caps the
  /// count at 3, so this is never exact beyond that.
  static String aboard(int members) => '$members a bordo';

  /// Trust cue for a vehicle, from the server trust level 0..2. Text, never
  /// color alone. Never implies an exact passenger count or device data.
  static String vehicleTrust(int? trust) {
    if (trust == 2) return 'Corroborado por vários passageiros';
    if (trust == 1) return 'Fonte única, bom sinal';
    return 'Fonte única ou sinal fraco';
  }

  /// Alias kept for tests and callers that name the cue differently.
  ///
  /// Returns the same trust cue as [vehicleTrust].
  static String trustLabel(int? trust) => vehicleTrust(trust);

  /// Alias kept for tests and callers that name the cue differently.
  ///
  /// Returns the same trust cue as [vehicleTrust].
  static String trustCue(int? trust) => vehicleTrust(trust);

  /// Alias kept for tests and callers that name the cue differently.
  ///
  /// Returns the same trust cue as [vehicleTrust].
  static String trustText(int? trust) => vehicleTrust(trust);

  /// Live summary chip when nothing is sharing. Neutral wording: no
  /// green dot reads as live while nothing is live.
  static const String homeLiveNone = 'Nenhum ao vivo';

  /// Live summary chip while the app is offline.
  static const String homeOffline = 'Sem conexão';

  /// Trust line under the empty live card, with a lock icon.
  static const String homeTrust =
      'Sua localização só é usada quando você pede.';

  /// Shortcut card state when the timetable has no more departures today.
  static const String homeNoMoreToday = 'Sem mais saídas hoje';

  /// Tomorrow hint under the no-more-today state, for example
  /// "Amanhã 06:10".
  static String homeTomorrowAt(String hhmm) => 'Amanhã $hhmm';

  /// Shortcut card state when the line has no usable timetable.
  static const String homeNoTime = 'Sem horário';

  /// Muted hint under the no-timetable state.
  static const String homeNoTimeHint =
      'Nenhum horário cadastrado para esta linha.';

  /// Toast after clearing the recent lines, with an undo action.
  static const String homeRecentsCleared = 'Recentes apagados.';

  /// Welcome card title.
  static const String welcomeTitle = 'Veja o ônibus no mapa.';

  /// Welcome card body.
  static const String welcomeBody =
      'Quem está a bordo compartilha a posição, sem cadastro.';

  /// Welcome card privacy link.
  static const String welcomePrivacy = 'Como funciona a privacidade';

  /// Coachmark pointing at the dock.
  static const String coachmark = 'Está no ônibus? Toque aqui.';

  // Search screen.

  /// Search field clear action.
  static const String searchClear = 'Limpar busca';

  /// Recent searches group.
  static const String searchRecents = 'Recentes';

  /// Suggestions group.
  static const String searchSuggestions = 'Sugestões';

  /// Lines group header.
  static const String searchLines = 'Linhas';

  /// Place search group header.
  static const String searchPlaces = 'Linhas que passam por';

  /// Caption shown on a place result row.
  static String searchPlacePassesBy(String place) => 'Passa por $place';

  /// No results title.
  static const String searchEmptyTitle = 'Nada encontrado';

  /// No results tip.
  static const String searchEmptyTip =
      'Tente o nome do bairro ou o código da linha.';

  // Lines screen.

  /// Lines screen title.
  static const String linesTitle = 'Linhas';

  /// Line count summary, for example "21 linhas".
  static const String linesCount = 'linhas';

  /// Timetable count suffix, for example "9 com horários".
  static const String linesWithTimes = 'com horários';

  /// Muted status of a line without timetable data.
  static const String linesNoTimetable = 'Sem horários ainda';

  /// Empty live state body when nothing is sharing.
  static const String linesNoLiveBody = homeNoLiveHint;

  /// Empty live state when offline: status unknown, timetables still work.
  static const String linesLiveOffline =
      'Sem conexão. Os horários continuam disponíveis.';

  /// Friendly detail for a line without timetable data.
  static const String linesNoTimetableBody =
      'Ainda não temos os horários desta linha. Está nesse ônibus? Toque '
      'em "Estou no ônibus".';

  /// All filter.
  static const String filterAll = 'Todas';

  /// Live filter.
  static const String filterLive = 'Ao vivo';

  /// Favorites filter.
  static const String filterFavorites = 'Favoritas';

  /// Live count suffix on a line row, for example "1 ao vivo".
  static const String oneLive = 'ao vivo';

  /// Next departure prefix on a line row.
  static const String nextDeparture = 'Próx.';

  /// Empty state for the live filter.
  static const String linesNoLive = 'Nenhuma linha ao vivo agora.';

  /// Empty state for the favorites filter.
  static const String linesNoFavorites =
      'Toque na estrela de uma linha para adicioná-la aos favoritos.';

  /// Toast after starring a line.
  static const String linesFavAdded = 'Linha adicionada aos favoritos.';

  /// Toast after unstarring a line.
  static const String linesFavRemoved = 'Linha removida dos favoritos.';

  /// Subtitle of a line with no live tracking and no terminals.
  static const String onlyTimetable = 'Só horários';

  /// Star toggle action label.
  static const String favorite = 'Favoritar';

  /// Star remove action label.
  static const String unfavorite = 'Remover dos favoritos';

  /// Per-line favorite action, for example "Favoritar linha 13".
  static String favoriteLine(String short) => 'Favoritar linha $short';

  /// Per-line unfavorite action, for example "Remover linha 13 dos favoritos".
  static String unfavoriteLine(String short) =>
      'Remover linha $short dos favoritos';

  /// Row action opening a line.
  static const String openLine = 'Abrir linha';

  // Line screen.

  /// Agora tab.
  static const String tabNow = 'Agora';

  /// Horários tab.
  static const String tabTimetable = 'Horários';

  /// Next departure hero.
  static const String nextDepartureHero = 'Próxima saída';

  /// Vehicles now section header.
  static const String vehiclesNow = 'Ônibus agora';

  /// Next departures section header.
  static const String nextDepartures = 'Próximas saídas';

  /// Line not found state.
  static const String lineNotFound = 'Linha não encontrada';

  /// Non shareable line note.
  static const String lineNoTracking =
      'Esta linha ainda não tem rastreamento ao vivo. Veja os horários.';

  /// Map loading placeholder.
  static const String mapLoading = 'Carregando mapa';

  /// Old position chip on the line screen.
  static const String lastPosition = 'Última posição';

  /// Data saver map button.
  static const String seeOnMap = 'Ver no mapa';

  /// Follow vehicle action.
  static const String follow = 'Seguir';

  /// Following vehicle chip.
  static const String following = 'Seguindo';

  /// Stop following vehicle.
  static const String stopFollowing = 'Parar de seguir';

  /// Locate-me action: centres the viewer dot at neighbourhood zoom.
  static const String myLocation = 'Minha localização';

  /// Nearest-bus action: centres the closest bus to the viewer.
  static const String nearestBus = 'Ônibus mais próximo';

  /// Attribution chip label.
  static const String attribution = '© OpenStreetMap contributors';

  /// Stale chip on the map.
  static const String noSignal = 'Sem sinal';

  /// Ship marker sheet header count, for example "2 ônibus".
  static const String vehicles = 'ônibus';

  /// Map semantics prefix, for example "Mapa da linha 66".
  static const String mapOfLine = 'Mapa da linha';

  // Timetable.

  /// Weekday day type.
  static const String dayWeekday = 'Dias úteis';

  /// Saturday day type.
  static const String daySaturday = 'Sábado';

  /// Sunday and holidays day type.
  static const String daySunday = 'Dom/Feriados';

  /// Origin selector label.
  static const String originLabel = 'Saída de';

  /// Empty timetable state.
  static const String timetableEmpty =
      'Sem horários cadastrados para este dia.';

  /// Small mark on the day tab for today.
  static const String todayMark = 'hoje';

  /// First departure label of the summary line.
  static const String timetableFirst = 'Primeira';

  /// Last departure label of the summary line.
  static const String timetableLast = 'Última';

  /// Empty day action switching to a day with data.
  static const String timetableSeeData = 'Ver dias úteis';

  /// Timetable footnote.
  static const String timetableFootnote =
      'Horários não oficiais. Atualizados em ';

  /// Sources link in the footnote.
  static const String sources = 'Fontes';

  // Trip flow.

  /// Dock idle label.
  static const String dockIdle = 'Estou no ônibus';

  /// Dock idle label on a shareable line screen.
  static const String dockIdleOnLine = 'Estou neste ônibus';

  /// Dock starting label.
  static const String dockStarting = 'Iniciando…';

  /// Dock active label prefix.
  static const String dockSharing = 'Compartilhando';

  /// Dock reconnect label.
  static const String dockReconnecting = 'Sem conexão. Tentando de novo';

  /// Dock GPS off label.
  static const String dockGpsOff = 'GPS desligado';

  /// Line chooser sheet title.
  static const String chooseLineTitle = 'Em qual linha você está?';

  /// Consent sheet title.
  static const String consentTitle = 'Compartilhar sua localização';

  /// Consent sheet body.
  static const String consentBody =
      'Para mostrar onde o ônibus está, coletamos a localização do seu '
      'celular enquanto a viagem estiver ativa. Inclusive com a tela '
      'bloqueada ou o app em segundo plano, no Android.';

  /// Consent sheet body variant for the web.
  static const String consentBodyWeb =
      'Para mostrar onde o ônibus está, coletamos a localização do seu '
      'celular enquanto esta página estiver aberta, durante a viagem.';

  /// Consent bullet: purpose.
  static const String consentBulletPurpose =
      'Só serve para posicionar o ônibus';

  /// Consent bullet: no identity.
  static const String consentBulletNoIdentity =
      'Não é ligada a nome, e-mail ou telefone';

  /// Consent bullet: deletion.
  static const String consentBulletDeleted = 'É apagada quando a viagem acaba';

  /// Consent bullet: anonymized trip data may improve predictions.
  static const String consentBulletLearning =
      'Dados anonimizados da viagem (rotas, paradas e tempos) podem ser '
      'mantidos para melhorar previsões, sem identificação';

  /// Consent bullet: others see the bus.
  static const String consentBulletOthers =
      'Outros veem o ônibus, não quem está nele. Se só você compartilha, a '
      'posição do ônibus é a sua.';

  /// Consent bullet: user control.
  static const String consentBulletControl = 'Você encerra quando quiser';

  /// Consent accept action.
  static const String consentAccept = 'Aceitar e continuar';

  /// Consent decline action.
  static const String consentDecline = 'Agora não';

  /// Privacy policy link inside the consent sheet.
  static const String privacyPolicy = 'Política de Privacidade';

  /// Permission pre-prompt body.
  static const String permissionPrompt =
      'Para compartilhar, o app precisa da sua localização em uso. Não '
      'pedimos localização o tempo todo.';

  /// Permission pre-prompt action.
  static const String permissionContinue = 'Continuar';

  /// Permission denied message.
  static const String permissionDenied =
      'A permissão de localização está desligada. Sem ela não dá para '
      'compartilhar a viagem.';

  /// Permission permanently denied action.
  static const String openSettings = 'Abrir ajustes';

  /// Approximate-location message: sharing needs Precise.
  static const String impreciseLocation =
      'A localização está aproximada. Para compartilhar a viagem, ative a '
      'localização precisa nas informações do app.';

  /// Location services off message.
  static const String locationOff = 'Ative a localização do celular.';

  /// Web location failure message.
  static const String locationOffWeb =
      'Não conseguimos sua localização. Verifique se a localização do '
      'celular está ligada e tente de novo.';

  /// Web unblock retry action.
  static const String alreadyAllowed = 'Já permiti, tentar de novo';

  /// Notification permission note on Android.
  static const String notificationNote =
      'Sem notificações, o Android pode encerrar o compartilhamento.';

  /// Unsupported context message.
  static const String unsupported =
      'Seu navegador não permite compartilhar a localização aqui.';

  /// Chrome and Edge unblock steps.
  static const String unblockChromium =
      'Toque no cadeado ao lado do endereço > Permissões > Localização > '
      'Permitir. Depois toque em Tentar de novo.';

  /// Safari unblock steps.
  static const String unblockSafari =
      'Toque em aA na barra de endereço > Ajustes do site > Localização > '
      'Permitir.';

  /// Firefox unblock steps.
  static const String unblockFirefox =
      'Toque no cadeado > Permissões > Localização > Permitir.';

  /// Unknown browser unblock steps.
  static const String unblockGeneric =
      'Abra as permissões do site no navegador e permita a localização.';

  /// Trip screen title.
  static const String tripTitle = 'Compartilhando viagem';

  /// Trip hero headline.
  static const String tripHero = 'Compartilhando sua posição no ônibus';

  /// Trip minimize action.
  static const String tripMinimize = 'Minimizar';

  /// Compact status line hint on the trip screen.
  static const String tripStatusDetails =
      'Toque para ver GPS, satélites e envio.';

  /// Compact status line while the trip is still starting.
  static const String tripStatusStarting = 'Iniciando compartilhamento.';

  /// Compact status line while sharing is paused.
  static const String tripStatusPaused = 'Compartilhamento pausado.';

  /// Compact status line while there is no connection.
  static const String tripStatusOffline = 'Sem conexão no momento.';

  /// Compact status line while sharing live without a known interval.
  static const String tripStatusLive = 'Compartilhando ao vivo.';

  /// Compact status line while sharing live with a known interval.
  static String tripStatusSending(int intervalS) =>
      'Enviando a cada $intervalS s.';

  /// Compact status line after the trip has ended.
  static const String tripStatusEnded = 'Viagem encerrada.';

  /// Connection row label.
  static const String connection = 'Conexão';

  /// Connection row value when connected.
  static const String connected = 'Conectado';

  /// GPS row label.
  static const String gps = 'GPS';

  /// GPS row value when good.
  static const String gpsGood = 'Bom';

  /// Device row label.
  static const String device = 'Seu celular';

  /// Leader role copy.
  static const String roleLeader = 'Enviando com mais frequência';

  /// Leader explanation.
  static const String roleLeaderHint =
      'Revezamos a cada poucos minutos para poupar a bateria de todos.';

  /// Follower role copy.
  static const String roleFollower = 'Modo economia';

  /// Follower explanation.
  static const String roleFollowerHint =
      'Outras pessoas também compartilham, então enviamos menos vezes.';

  /// Waiting role copy.
  static const String roleWaiting = 'Aguardando o ônibus sair…';

  /// Offline role copy.
  static const String roleOffline =
      'Sem conexão. Vamos retomar assim que voltar.';

  /// Android battery tip.
  static const String batteryTip =
      'Se parar sozinho, defina a bateria do app como "Sem restrições".';

  /// Battery exemption card shown on the trip screen while offline.
  /// Names the cause (the OS battery optimization stopped our uploads)
  /// and asks for the one-tap exemption that fires the system dialog.
  static const String batteryExemptionTitle =
      'A economia de bateria pausou o compartilhamento';

  /// Battery exemption card body.
  static const String batteryExemptionBody =
      'O envio parou para economizar bateria. Quem espera o ônibus deixa de '
      'vê-lo. Libere uma vez para continuar até você descer.';

  /// Battery exemption card action.
  static const String batteryExemptionAction = 'Manter ativo';

  /// Toast after the exemption is granted.
  static const String batteryExemptionGranted =
      'Pronto. O compartilhamento continua com a tela apagada.';

  /// Toast when the exemption is not granted. Sharing continues anyway.
  static const String batteryExemptionKept =
      'Tudo bem. Vamos continuar tentando compartilhar.';

  /// Share start failed: could not reach the server.
  static const String shareNoConnection =
      'Sem conexão com o servidor. Verifique a internet e tente de novo.';

  /// Share start failed: no location fix within the wait window.
  static const String shareNoGps =
      'Não conseguimos obter sua localização. Vá para um lugar aberto e '
      'tente de novo.';

  /// Share start failed: server rate or capacity limits.
  static const String shareBusy =
      'Muitas pessoas tentando agora. Aguarde um pouco e tente de novo.';

  /// Share start failed: too many people sharing at once (UI_SPEC 14).
  static const String capacity =
      'Muitas pessoas compartilhando agora. Tente em instantes.';

  /// Share start failed: fix outside the served area.
  static const String shareOutsideArea =
      'Você está fora da área atendida pelo Pontual.';

  /// Share start failed: anything else.
  static const String shareStartFailed =
      'Não foi possível iniciar a viagem. Tente de novo.';

  /// Progress sheet title while starting a trip.
  static const String shareProgressTitle = 'Iniciando viagem';

  /// Progress phase: device location services check.
  static const String sharePhaseServices = 'Verificando celular';

  /// Progress phase: remote flags fetch.
  static const String sharePhaseConfig = 'Buscando configuração';

  /// Progress phase: consent sheet.
  static const String sharePhaseConsent = 'Consentimento';

  /// Progress phase: system permission.
  static const String sharePhasePermission = 'Permissão do sistema';

  /// Progress phase: device registration.
  static const String sharePhaseRegister = 'Registrando celular';

  /// Progress phase: first GPS fix wait.
  static const String sharePhaseGps = 'Aguardando GPS';

  /// Progress phase: trip start request.
  static const String sharePhaseStart = 'Iniciando viagem';

  /// Progress sheet cancel action.
  static const String shareProgressCancel = 'Cancelar';

  /// Screen-reader status for a pending phase.
  static const String sharePhaseStatusPending = 'pendente';

  /// Screen-reader status for an active phase.
  static const String sharePhaseStatusActive = 'em andamento';

  /// Screen-reader status for a done phase.
  static const String sharePhaseStatusDone = 'concluída';

  /// Screen-reader status for a failed phase.
  static const String sharePhaseStatusFailed = 'falhou';

  /// Progress sheet retry action after a failure.
  static const String shareProgressRetry = 'Tentar de novo';

  /// Progress sheet close action after a failure.
  static const String shareProgressClose = 'Fechar';

  /// Progress sheet expandable technical details title.
  static const String shareProgressDetails = 'Detalhes técnicos';

  /// GPS wait hint shown under the active GPS phase.
  static const String shareGpsTip =
      'Vá para um lugar aberto, com vista para o céu.';

  /// Web trip note about battery: the screen stays on.
  static const String webWakeNote =
      'A tela fica ligada durante a viagem. Abaixe o brilho para economizar '
      'bateria.';

  /// Web trip note when the rider turned the screen-on toggle off. It
  /// must not claim the display stays on.
  static const String webWakeOffNote =
      'Tela ligada desativada. Mantenha a tela ligada e esta página visível '
      'para continuar compartilhando.';

  /// Shown when the browser cannot hold a wake lock.
  static const String webWakeUnsupported =
      'Este navegador não mantém a tela ligada. Abaixe o brilho e não troque '
      'de aba.';

  /// Shown while a web trip is paused for a hidden page.
  static const String webHiddenPaused =
      'Tela oculta: compartilhamento pausado. Volte para esta aba para continuar.';

  /// iOS install hint title.
  static const String installHintTitle = 'Instale o Pontual';

  /// iOS install hint steps for the Safari share sheet.
  static const String installHintBody =
      'No Safari, toque em Compartilhar e depois em "Adicionar à Tela de Início" para abrir como app.';

  /// iOS install hint dismiss button.
  static const String installHintDismiss = 'Entendi';

  /// Android app download title.
  static const String androidAppTitle = 'Use o app Android';

  /// Android app download body.
  static const String androidAppBody =
      'Com o app Android, você compartilha mesmo com a tela desligada e '
      'economiza bateria. Baixe direto do GitHub. O mapa continua aqui no '
      'navegador.';

  /// Android app download action.
  static const String androidAppDownload = 'Baixar app';

  /// Android download row in Settings (web only).
  static const String androidAppDownloadRow = 'Baixar app para Android';

  /// Hint under the Android download row.
  static const String androidAppDownloadRowHint =
      'Instale o APK mais recente para compartilhar com a tela desligada.';

  /// Web keep open banner.
  static const String webKeepOpen =
      'Mantenha esta tela aberta e o celular desbloqueado.';

  /// Web brightness tip.
  static const String webBrightness =
      'A tela fica ligada durante a viagem. Abaixe o brilho para economizar '
      'bateria.';

  /// End trip action.
  static const String endTrip = 'Desci - encerrar viagem';

  /// Trip stop button label (V4).
  static const String tripStop = 'Desci do ônibus';

  /// Caption above the stop button. True in code: stopping ends the
  /// trip locally first, then best-effort ends it on the server.
  static const String tripStopCaption =
      'Encerra a viagem e para de enviar sua posição.';

  /// Semantic label of the stop button.
  static const String tripStopSemantic =
      'Encerrar viagem e parar de compartilhar';

  /// Test-only force-ping button label. Shown only behind the
  /// FORCE_PING_BUTTON dart-define, never in production builds.
  static const String forcePingTest = 'Enviar posição agora (teste)';

  /// Toast after a forced ping is queued.
  static const String forcePingSent = 'Ping enviado.';

  /// Toast when there is nothing to send yet.
  static const String forcePingNoFix = 'Sem posição ainda.';

  // Trip metrics panel.

  /// GPS metric label.
  static const String metricLabelGps = 'GPS';

  /// Satellite metric label.
  static const String metricLabelSats = 'Satélites';

  /// Send metric label.
  static const String metricLabelSend = 'Envio';

  /// Accuracy value, for example "±8 m". The sign marks an estimate.
  static String metricAccuracy(int meters) => '±$meters m';

  /// Send interval value, for example "15 s".
  static String metricInterval(int seconds) => '$seconds s';

  /// Satellites used value, for example "7".
  static String metricSatsValue(int used) => '$used';

  /// Satellites in view detail, for example "de 12 em vista".
  static String metricSatsInView(int view) => 'de $view em vista';

  /// Satellite value when the receiver sees none.
  static const String metricSatsNone = 'Sem satélites';

  /// Satellite detail before the first native sample arrives.
  static const String metricSatsWaitingDetail = 'Buscando satélites';

  /// Satellite detail on platforms without a native GNSS channel.
  static const String metricSatsUnavailableDetail = 'Indisponível no navegador';

  /// Value shared by every metric that has no reading yet.
  static const String metricNoReading = 'Sem leitura';

  /// GPS detail against the publish gate.
  static String metricGpsLimitDetail(int maxM) => 'Aceito até $maxM m';

  /// GPS detail above the weak threshold.
  static const String metricGpsWeakDetail = 'Precisão limitada';

  /// GPS detail with no fix yet.
  static const String metricGpsNoFixDetail = 'Vá para um lugar aberto';

  /// GPS detail while waiting for the first fix.
  static const String metricGpsSearchingDetail = 'Aguardando sinal';

  /// GPS detail when location services are off.
  static const String metricGpsOffDetail = 'Ative para continuar';

  /// GPS detail when the OS permission was revoked.
  static const String metricGpsPermissionDetail = 'Permissão desativada';

  /// GPS detail for approximate-only grants.
  static const String metricGpsImpreciseDetail = 'Ative a precisão exata';

  /// Send value while the trip is still starting.
  static const String metricSendStarting = 'Iniciando';

  /// Send detail while the trip is still starting.
  static const String metricSendStartingDetail = 'Preparando o envio';

  /// Send detail while waiting for the bus to move.
  static const String metricSendWaiting = 'Aguardando o ônibus';

  /// Send detail on the leader role.
  static const String metricSendLeader = 'Com mais frequência';

  /// Send detail on the follower role.
  static const String metricSendFollower = 'Modo economia';

  /// Send detail when the last success is stale.
  static const String metricSendStale = 'Envio atrasado';

  /// Send detail while offline. Matches the resume wording in roleOffline.
  static const String metricSendOfflineDetail = 'Retomamos ao voltar';

  /// Send detail before the first server interval arrives.
  static const String metricSendCalculating = 'Calculando intervalo';

  /// Fallback send detail when the role is unknown but connected.
  static const String metricSendIntervalDetail = 'Intervalo atual';

  /// Combined screen-reader sentence for one metric.
  static String metricSemantics(String label, String value, String detail) =>
      '$label: $value. $detail';

  /// Short connection value while steady offline.
  static const String connOffline = 'Sem conexão';

  /// Short connection value while starting or retrying.
  static const String connReconnecting = 'Reconectando';

  /// Short GPS value when accuracy is coarse.
  static const String gpsWeak = 'Fraco';

  /// Short GPS value when location services are off.
  static const String gpsOffShort = 'Desligado';

  /// Short GPS value when the permission was revoked.
  static const String gpsNoPermission = 'Sem permissão';

  /// Short GPS value while the grant is approximate-only.
  static const String gpsImprecise = 'Aproximada';

  /// Short GPS value while waiting for the first fix.
  static const String gpsSearching = 'Procurando sinal';

  /// Satellite count subtitle on the GPS tile, for example "3 satélites".
  static String satsInFix(int n) => n == 1 ? '1 satélite' : '$n satélites';

  /// Short device value when the phone is fine.
  static const String deviceScreenOn = 'Tela ligada';

  /// Short device value when the battery is low.
  static const String deviceLowBattery = 'Bateria baixa';

  /// Starting state title.
  static const String tripStarting = 'Iniciando…';

  /// Weak GPS banner.
  static const String gpsWeakBanner =
      'Sinal de GPS fraco. Sua posição pode ficar imprecisa.';

  /// GPS-off banner with the action to open settings.
  static const String gpsOffBanner =
      'GPS desligado. Ative para continuar compartilhando.';

  /// Action opening the system location settings.
  static const String activateGps = 'Ativar GPS';

  /// Permission-revoked banner.
  static const String permissionBanner = 'Permissão de localização desativada.';

  /// Low-battery banner.
  static const String lowBatteryBanner =
      'Bateria baixa. Se acabar, o compartilhamento para.';

  /// Single keep-awake tip on Android (neutral, shown once). Sharing
  /// continues through the foreground-service notification with the
  /// screen off and the phone locked.
  static const String keepAwakeTip =
      'Você pode desligar a tela e bloquear o celular. O compartilhamento '
      'continua pelo aviso na notificação.';

  /// Single keep-awake tip on the web (tab must stay visible, and the
  /// screen-on toggle controls automatic screen lock).
  static const String keepAwakeTipWeb =
      'Mantenha esta aba aberta e visível. A tela sempre ligada evita o '
      'bloqueio automático; abaixe o brilho para economizar bateria.';

  /// Screen-on toggle label while the wake lock is off.
  static const String screenOnOff = 'Manter tela ligada';

  /// Screen-on toggle label while the wake lock is on.
  static const String screenOnOn = 'Tela ligada';

  /// Screen-reader label for the off state, naming the action.
  static const String screenOnOffSemantic =
      'Manter a tela ligada durante a viagem';

  /// Screen-reader label for the on state, naming the action.
  static const String screenOnOnSemantic =
      'Tela ligada. Toque para permitir que a tela apague';

  /// Short caption when enabling the wake lock fails.
  static const String screenOnUnsupported =
      'Não foi possível manter a tela ligada neste aparelho.';

  /// Short relative time in pt-BR: "há 8 s", "há 1 min", "há 12 min".
  /// Negative inputs clamp to zero: a success timestamp newer than the
  /// cached render clock is "há 0 s", never "-3s". See TripHero.
  static String agoShort(int secondsS) {
    final int s = secondsS < 0 ? 0 : secondsS;
    if (s < 60) {
      return 'há $s s';
    }
    final int minutes = s ~/ 60;
    if (minutes < 60) {
      return 'há $minutes min';
    }
    return 'há ${minutes ~/ 60} h';
  }

  /// Elapsed trip time in pt-BR: "há 12 min".
  static String elapsedAgo(int secondsS) => agoShort(secondsS);

  /// Long relative time for screen readers: "há 8 segundos".
  /// Negative inputs clamp to zero, like [agoShort].
  static String agoLong(int secondsS) {
    final int s = secondsS < 0 ? 0 : secondsS;
    if (s < 60) {
      return s == 1 ? 'há 1 segundo' : 'há $s segundos';
    }
    final int minutes = s ~/ 60;
    if (minutes < 60) {
      return minutes == 1 ? 'há 1 minuto' : 'há $minutes minutos';
    }
    final int hours = minutes ~/ 60;
    return hours == 1 ? 'há 1 hora' : 'há $hours horas';
  }

  /// End card confirm action (V4).
  static const String endDone = 'Concluído';

  /// Stop sharing action on the settings sharing banner.
  static const String stop = 'Parar';

  /// Sharing banner message for [line], the shared line id or label from
  /// the live sharing state.
  static String sharingNow(String line) =>
      'Você está compartilhando a linha $line';

  /// End card title.
  static const String endTitle = 'Viagem encerrada. Obrigado por ajudar.';

  /// End card action.
  static const String endBack = 'Voltar às linhas';

  /// Automatic end reason: idle.
  static const String endIdle =
      'Encerramos: o celular ficou parado por 10 minutos.';

  /// Automatic end reason: walking timeout.
  static const String endWalking =
      'Encerramos porque parecia que você já tinha descido.';

  /// Automatic end reason: maximum duration.
  static const String endMax =
      'Encerramos porque a viagem atingiu o tempo máximo ou ficou sem sinal.';

  /// Automatic end reason: server timeout after a long web gap.
  static const String endTimeout =
      'Encerramos porque a viagem ficou sem sinal por muito tempo.';

  /// Automatic end reason: sharing stopped unexpectedly.
  static const String endService =
      'Encerramos porque o compartilhamento parou. Tente de novo.';

  /// Automatic end reason: GPS off.
  static const String endGps =
      'Encerramos porque a localização ficou desligada.';

  /// Automatic end reason: permission removed.
  static const String endPermission =
      'Encerramos porque a permissão de localização foi removida.';

  /// Automatic end reason: inconsistent data.
  static const String endAbuse = 'Encerramos por envios inconsistentes.';

  /// Automatic end reason: server maintenance.
  static const String endServer = 'Serviço em manutenção. Tente mais tarde.';

  /// Local kudos counter, for example "Você já ajudou 3 viagens".
  static String kudos(int trips) =>
      trips == 1 ? 'Você já ajudou 1 viagem' : 'Você já ajudou $trips viagens';

  // Passenger reports (D82).

  /// Entry action on the line sheet.
  static const String reportAction = 'Avisar';

  /// Report sheet title.
  static const String reportSheetTitle = 'O que está acontecendo?';

  /// Waiting report label.
  static const String reportWaiting = 'Esperando no ponto';

  /// Waiting report hint.
  static const String reportWaitingHint =
      'Você está neste ponto esperando o ônibus.';

  /// Full bus report label.
  static const String reportFull = 'Ônibus lotado';

  /// Full bus report hint.
  static const String reportFullHint = 'Está cheio e não está parando.';

  /// Broken bus report label.
  static const String reportBroken = 'Ônibus quebrado';

  /// Broken bus report hint.
  static const String reportBrokenHint = 'O ônibus parou ou quebrou.';

  /// Blocked access report label.
  static const String reportBlocked = 'Acesso bloqueado';

  /// Blocked access report hint.
  static const String reportBlockedHint = 'O ponto ou o portão está bloqueado.';

  /// Primary action in the report sheet.
  static const String reportSubmit = 'Enviar aviso';

  /// Static loading label while the report is in flight.
  static const String reportSending = 'Enviando aviso…';

  /// Success toast.
  static const String reportSent = 'Aviso enviado. Obrigado.';

  /// Offline failure.
  static const String reportOffline =
      'Sem conexão. Não foi possível avisar agora.';

  /// Rate-limit failure.
  static const String reportRate =
      'Muitos avisos em pouco tempo. Tente de novo em alguns minutos.';

  /// Per-line cap failure.
  static const String reportQuota =
      'Muitos avisos nesta linha agora. Tente de novo em alguns minutos.';

  /// Server kill switch.
  static const String reportDisabled = 'Avisos indisponíveis no momento.';

  /// Disclosure under the report sheet.
  static const String reportPrivacy =
      'O aviso é público e anônimo. Usamos só uma área aproximada de 150 m, '
      'nunca a posição exata. Para evitar abuso, o celular recebe um código '
      'anônimo. Some em até 2 horas.';

  /// Honesty footnote on report surfaces.
  static const String reportDisclaimer =
      'Relatos de passageiros. Podem estar desatualizados.';

  /// One-time location notice title.
  static const String reportLocationTitle = 'Usar sua localização aproximada?';

  /// One-time location notice body.
  static const String reportLocationBody =
      'Para mostrar onde você está esperando, o app lê sua localização uma '
      'vez e envia apenas uma área de cerca de 150 m. A posição exata não é '
      'enviada nem guardada. O aviso é público e some em até 2 horas.';

  /// Location notice bullet: one read.
  static const String reportLocationBulletOnce =
      'Só uma leitura, no momento de avisar.';

  /// Location notice bullet: approximate area.
  static const String reportLocationBulletArea =
      'Área aproximada, não um pino no mapa.';

  /// Location notice bullet: can decline.
  static const String reportLocationBulletDeny =
      'Você pode negar e continuar vendo o mapa.';

  /// Location notice accept action.
  static const String reportLocationAccept = 'Usar minha localização';

  /// Location notice decline action.
  static const String reportLocationDeny = 'Agora não';

  /// Inline note for area-based kinds.
  static const String reportLocationNote =
      'Lemos sua localização uma vez para mostrar a área.';

  /// Static loading label while the one-shot fix is running.
  static const String reportLocating = 'Obtendo localização…';

  /// Card title when the one-shot fix failed.
  static const String reportLocationUnavailable = 'Localização indisponível';

  /// Permission denied, retryable.
  static const String reportLocationDenied =
      'Sem a localização, não dá para mostrar onde você está esperando.';

  /// Permission permanently denied.
  static const String reportLocationBlocked =
      'A localização está bloqueada para este app. Abra os ajustes para '
      'permitir.';

  /// Device location services off.
  static const String reportLocationServicesOff =
      'Ative a localização do celular para avisar onde você está.';

  /// Fix too coarse for a 150 m cell.
  static const String reportLocationImprecise =
      'Sua localização está imprecisa. Tente de novo perto de uma janela ou '
      'ao ar livre.';

  /// Fix timeout.
  static const String reportLocationTimeout =
      'Não conseguimos sua localização agora. Tente de novo.';

  /// Fix outside the served city.
  static const String reportLocationOutsideArea =
      'Você está fora da área de cobertura do app.';

  /// Unknown location failure.
  static const String reportLocationUnknown =
      'Não foi possível usar sua localização agora. Tente de novo.';

  /// Detail line with a rounded distance to the report area.
  static String reportAreaNear(int meters) =>
      'Perto de você, a cerca de $meters m';

  /// Detail line when the viewer location is unknown.
  static const String reportAreaApprox = 'Área aproximada de 150 m';

  /// Own report marker.
  static const String reportMine = 'Seu aviso';

  /// Retract action.
  static const String reportRetract = 'Remover meu aviso';

  /// Retract success toast.
  static const String reportRetracted = 'Aviso removido.';

  /// Waiting count with at least two people.
  static String reportPeopleWaiting(int count) =>
      count >= 5 ? '5+ pessoas esperando' : '$count pessoas esperando';

  /// Waiting count for a single reporter, privacy-preserving.
  static const String reportSomeoneWaiting = 'Alguém está esperando aqui';

  /// Incident with a single source.
  static const String reportOneReport = '1 relato recente';

  /// Incident with several sources.
  static String reportPeopleReported(int count) =>
      count >= 5 ? '5+ pessoas relataram' : '$count pessoas relataram';

  /// Compact waiting chip with one reporter.
  static const String reportChipSomeone = 'Alguém esperando';

  /// Compact waiting chip with several reporters.
  static String reportChipWaiting(int count) =>
      count >= 5 ? '5+ esperando' : '$count esperando';

  /// Compact incident chip.
  static String reportChipIncident(String label, String age) => '$label · $age';

  /// Relative time now.
  static const String reportAgeNow = 'agora';

  /// Relative time in minutes.
  static String reportAgeMinutes(int minutes) => 'há $minutes min';

  /// Relative time in hours.
  static String reportAgeHours(int hours) => 'há $hours h';

  /// Trip screen report action.
  static const String reportTripAction = 'Avisar problema';

  /// Trip screen report semantic label.
  static const String reportTripSemantic = 'Avisar problema neste ônibus';

  /// Section title for the full report list.
  static const String reportListTitle = 'Avisos desta linha';

  /// Neutral fallback for a report kind this version does not know.
  static const String reportUnknown = 'Aviso';

  /// Overflow chip label.
  static String reportMore(int count) => '+$count';

  /// Report detail age sentence.
  static String reportReportedAgo(String age) => 'Enviado $age';

  /// Report detail update sentence.
  static String reportUpdatedAgo(String age) => 'Atualizado $age';

  // Personal arrival at the rider's stop (line screen).

  /// Card title when the rider is at or very near the stop.
  static const String myStopTitle = 'Seu ponto';

  /// Card title when the nearest stop is a short walk away.
  static const String myStopNearby = 'Ponto mais próximo';

  /// Opt-in prompt title.
  static const String myStopEnable = 'Ver quando chega no meu ponto';

  /// Short opt-in action.
  static const String myStopEnableShort = 'Ver meu ponto';

  /// Privacy line under the opt-in.
  static const String myStopPrivacy =
      'Sua localização fica no celular. Sua posição não é enviada.';

  /// Location note title.
  static const String myStopPrivacyTitle = 'Usar sua localização?';

  /// Location note body.
  static const String myStopPrivacyBody =
      'Usamos sua localização só neste celular para achar o ponto mais '
      'próximo. A posição exata não é enviada.';

  /// Location note primary action.
  static const String myStopUseLocation = 'Usar minha localização';

  /// Location note dismiss action.
  static const String myStopNotNow = 'Agora não';

  /// Loading while the learned stops load.
  static const String myStopLoading = 'Procurando seu ponto…';

  /// Loading while the ETA request runs.
  static const String myStopCalculating = 'Calculando…';

  /// Distance from the rider to the nearest stop.
  static String myStopDistance(int meters) => 'a $meters m de você';

  /// ETA to the rider's stop.
  static String myStopEta(int minutes) => '~$minutes min';

  /// ETA caption.
  static const String myStopEtaCaption = 'até o seu ponto';

  /// The bus is at or next to the stop.
  static const String myStopArriving = 'Chegando';

  /// No bus approaching the stop.
  static const String myStopNoApproaching =
      'Nenhum ônibus chegando ao seu ponto agora.';

  /// No learned stops for this line.
  static const String myStopNoStops =
      'Ainda não há pontos mapeados nesta linha.';

  /// No learned stop within the search radius.
  static const String myStopNoStopNear = 'Nenhum ponto mapeado perto de você.';

  /// Refresh action.
  static const String myStopRefresh = 'Atualizar meu ponto';

  /// The fix is old.
  static const String myStopExpired =
      'Ponto desatualizado. Atualize para continuar.';

  /// The fix is too coarse.
  static const String myStopImprecise =
      'Sua localização está aproximada. Ative a localização precisa para '
      'achar o ponto certo.';

  /// The fix is outside the served area.
  static const String myStopOutsideArea =
      'Você está fora da área de cobertura do app.';

  /// The fix timed out.
  static const String myStopTimeout =
      'Não conseguimos sua localização agora. Tente de novo.';

  /// Permission denied in the line screen context.
  static const String myStopPermissionDenied =
      'Sem a localização, não dá para achar o ponto mais próximo.';

  /// Permission blocked in the line screen context.
  static const String myStopBlocked =
      'A localização está bloqueada para este app. Abra os ajustes para '
      'permitir.';

  /// Location services off in the line screen context.
  static const String myStopServicesOff =
      'Ative a localização do celular para achar o ponto mais próximo.';

  /// No estimate for the chosen stop.
  static const String myStopNoEstimate = 'Sem previsão agora.';

  /// Map marker semantics.
  static String myStopMapLabel(int meters) =>
      'Seu ponto, a $meters metros de você';

  /// Header summary when the lead bus has an ETA.
  static String myStopHeaderEta(int minutes) => 'No seu ponto, ~$minutes min';

  /// Header summary when the lead bus is arriving.
  static const String myStopHeaderArriving = 'No seu ponto, chegando';

  /// Per-vehicle ETA to the rider's stop.
  static String myStopEtaUntilYou(int minutes) => '~$minutes min até você';

  /// Per-vehicle arriving state.
  static const String myStopArrivingUntilYou = 'chegando até você';

  /// Per-vehicle passed state.
  static const String myStopPassedUntilYou = 'já passou do seu ponto';

  /// Per-vehicle no-estimate state.
  static const String myStopNoEstimateUntilYou = 'sem previsão até você';

  /// Information sheet title.
  static const String myStopHow = 'Como calculamos';

  /// Information sheet body.
  static const String myStopInfoBody =
      'A previsão usa as posições recentes dos ônibus, o ritmo atual e o '
      'histórico de viagens neste trecho e horário. É uma estimativa, não '
      'uma garantia.';

  /// Sample count sentence.
  static String myStopInfoSample(int trips) => trips == 1
      ? 'Baseado em 1 viagem neste horário.'
      : 'Baseado em $trips viagens neste horário.';

  /// Low-sample sentence.
  static const String myStopInfoNoSample =
      'Ainda temos poucas viagens neste horário; a confiança é baixa.';

  /// Screen-reader sentence with minutes.
  static String myStopA11y(int minutes, int meters) =>
      'Seu ônibus chega em cerca de ${minutes == 1 ? '1 minuto' : '$minutes minutos'} no ponto a '
      '$meters metros de você.';

  /// Screen-reader sentence when arriving.
  static String myStopA11yArriving(int meters) =>
      'Seu ônibus está chegando no ponto a $meters metros de você.';

  // Future features (flagged off, UI_SPEC 13-14).

  /// Alerts sheet title.
  static const String alertTitle = 'Avisar quando faltar';

  /// Alerts sheet save action.
  static const String alertSave = 'Salvar';

  /// In-app banner when a saved alert rule fires for this line (D30).
  /// Local only: the bus is live on this line right now.
  static const String alertFiring =
      'Alerta: tem ônibus desta linha agora na rota.';

  /// Line history tab.
  static const String tabHistory = 'Histórico';

  /// Reliability card text for a typical delay in minutes.
  static String typicalDelayOf(int minutes) =>
      'Costuma atrasar cerca de $minutes min neste horário';

  /// Reliability window label (recent 4h observations).
  static const String reliabilityRecentWindow = 'Observações recentes (4 h)';

  /// Reliability median headway in minutes.
  static String reliabilityMedian(int minutes) => 'Mediana: $minutes min';

  /// Reliability p90 headway in minutes.
  static String reliabilityP90(int minutes) => 'p90: $minutes min';

  /// Prediction confidence levels.
  static const String confLow = 'Confiança baixa';

  /// Prediction confidence levels.
  static const String confMid = 'Confiança média';

  /// Prediction confidence levels.
  static const String confHigh = 'Confiança alta';

  /// Returns the confidence label for [level] 0 to 2.
  static String confidenceLabel(int level) {
    if (level <= 0) {
      return confLow;
    }
    if (level == 1) {
      return confMid;
    }
    return confHigh;
  }

  /// Recent pace phrases shown next to the confidence meter (UI_SPEC 14).
  static const String paceFaster =
      'Ritmo recente deste ônibus: um pouco mais rápido que o normal';

  /// Recent pace phrases shown next to the confidence meter (UI_SPEC 14).
  static const String paceNormal =
      'Ritmo recente deste ônibus: dentro do normal';

  /// Recent pace phrases shown next to the confidence meter (UI_SPEC 14).
  static const String paceSlower =
      'Ritmo recente deste ônibus: um pouco mais lento que o normal';

  /// Prediction explanation sheet title (UI_SPEC 14).
  static const String predictionInfoTitle = 'Como calculamos';

  /// One-paragraph estimate explanation (UI_SPEC 14).
  static const String predictionInfoBody =
      'A previsão usa as posições mais recentes e o ritmo habitual desta '
      'linha neste horário. Ela é uma estimativa, não uma posição ao vivo, '
      'e pode mudar.';

  /// Walking prompt title.
  static const String walkingTitle = 'Você ainda está no ônibus?';

  /// Walking prompt confirm.
  static const String walkingYes = 'Sim, continuar';

  /// Walking prompt decline.
  static const String walkingNo = 'Desci';

  // Settings, privacy, about.

  /// Settings title.
  static const String settingsTitle = 'Ajustes';

  /// Appearance section.
  static const String sectionAppearance = 'Aparência';

  /// Sharing section.
  static const String sectionSharing = 'Compartilhamento';

  /// Data and performance section.
  static const String sectionData = 'Dados e desempenho';

  /// Privacy and help section.
  static const String sectionPrivacyHelp = 'Privacidade e ajuda';

  /// About section.
  static const String sectionAbout = 'Sobre';

  /// One-line privacy summary under the help header.
  static const String privacySummary =
      'Sem cadastro. Usamos sua localização só quando você pede.';

  /// Theme row.
  static const String theme = 'Tema';

  /// System theme option.
  static const String themeSystem = 'Sistema';

  /// Light theme option.
  static const String themeLight = 'Claro';

  /// Dark theme option.
  static const String themeDark = 'Escuro';

  /// Data saver row.
  static const String dataSaver = 'Economia de dados';

  /// Data saver description.
  static const String dataSaverHint =
      'Abre a linha em lista primeiro e carrega o mapa só quando você pedir.';

  /// Diagnostics opt-in row.
  static const String diagnosticsOptIn = 'Enviar diagnósticos';

  /// Diagnostics opt-in description.
  static const String diagnosticsOptInHint =
      'Envia falhas anônimas para ajudar a melhorar o app. Sem localização '
      'ou dados pessoais.';

  /// Reduce animations row.
  static const String reduceMotion = 'Reduzir animações';

  /// Reduce animations description.
  static const String reduceMotionHint =
      'Menos movimento nas transições. Ajuda a economizar bateria.';

  /// Clear local data row.
  static const String clearLocalData = 'Limpar dados locais';

  /// Clear local data description.
  static const String clearLocalDataHint =
      'Remove favoritos, recentes, atalhos e cache deste celular. O código do celular e o consentimento ficam.';

  /// Clear local data confirmation title.
  static const String clearLocalDataTitle = 'Limpar dados locais?';

  /// Clear local data confirmation body.
  static const String clearLocalDataBody =
      'Remove favoritos, recentes, atalhos, avisos e o cache de horários deste celular. O código do celular e o consentimento continuam. Não pode ser desfeito.';

  /// Clear local data confirm action.
  static const String clearLocalDataConfirm = 'Limpar';

  /// Toast after clearing local data.
  static const String localDataCleared = 'Dados locais removidos';

  /// How sharing works row.
  static const String howSharing = 'Como funciona';

  /// Battery tips row.
  static const String batteryTips = 'Dicas de bateria';

  /// Privacy entry row.
  static const String privacyData = 'Privacidade e dados';

  /// About entry row.
  static const String about = 'Sobre o Pontual';

  /// Install row.
  static const String install = 'Instalar';

  /// Version row prefix.
  static const String versionPrefix = 'versão';

  /// Timetable date prefix.
  static const String timetablesPrefix = 'Horários: ';

  /// Settings footer timetable prefix with the update wording.
  static const String timetablesUpdatedPrefix = 'Horários atualizados em ';

  /// Delete my data action.
  static const String privacyDelete = 'Apagar meus dados';

  /// Delete confirmation title.
  static const String privacyDeleteTitle = 'Apagar meus dados?';

  /// Delete confirmation body.
  static const String privacyDeleteBody =
      'Encerra sua viagem, apaga os dados deste celular no servidor e volta para o início.';

  /// Delete confirm action.
  static const String privacyConfirmDelete = 'Apagar';

  /// Offline delete message.
  static const String privacyOffline =
      'Sem conexão. Tente novamente quando estiver online.';

  /// Stop contributing to learning aggregates.
  static const String privacyStopLearning =
      'Parar de contribuir com dados agregados';

  /// Stop contributing confirmation title.
  static const String privacyStopLearningTitle =
      'Parar de contribuir com dados agregados?';

  /// Stop contributing confirmation body.
  static const String privacyStopLearningBody =
      'As próximas viagens não vão gerar rotas, paradas ou tempos agregados. '
      'Os agregados já gerados não podem ser ligados ao seu aparelho e não '
      'serão recalculados. Esta ação não pode ser desfeita no app.';

  /// Stop contributing confirm action.
  static const String privacyConfirmStopLearning = 'Parar';

  /// Stop contributing success message.
  static const String privacyStopLearningDone =
      'Contribuição com dados agregados encerrada.';

  /// Stop contributing offline message.
  static const String privacyStopLearningOffline =
      'Sem conexão. Nada foi alterado; tente novamente.';

  /// Revoke consent action.
  static const String privacyRevoke = 'Revogar consentimento';

  /// Revoke confirmation.
  static const String privacyRevoked =
      'Consentimento revogado neste celular. Vamos pedir de novo na próxima viagem.';

  /// Terms row.
  static const String privacyTerms = 'Termos de Uso';

  /// Collection summary title.
  static const String privacyCollectsTitle = 'O que coletamos';

  /// Contact row.
  static const String contactUs = 'Falar conosco';

  /// Collection summary mirroring the data inventory.
  static const List<String> collectsSummary = <String>[
    'Código anônimo do celular, sem nome ou e-mail.',
    'Versão do consentimento que você aceitou e quando.',
    'Durante a viagem: posição, velocidade, direção, precisão e bateria (só na memória).',
    'Ao descer, a posição some na hora. Sem histórico.',
    'Avisos: tipo, linha, área aproximada (~150 m), horário do servidor e contagem, públicos por até 2 h.',
    'Agregados de rotas, paradas e tempos, sem ligação com o aparelho ou a viagem.',
    'Quem só olha o mapa não cria registro nenhum.',
    'Nunca: nome, e-mail, telefone, fotos ou microfone.',
  ];

  /// OSM copyright page opened by the attribution chip and the about row.
  static const String osmCopyrightUrl =
      'https://www.openstreetmap.org/copyright';

  /// Public source repository. Matches the git remote of this project.
  static const String repoUrl =
      'https://github.com/EduLGFon/pontual-bus-tracking';

  /// About disclaimer.
  static const String aboutDisclaimer =
      'App independente e não oficial. Não é da Viação São Gabriel nem da '
      'Prefeitura de São Mateus.';

  /// About sources title.
  static const String aboutSourcesTitle = 'Fontes dos dados';

  /// About source line.
  static const String aboutSourceLines =
      'Linhas e horários: transcritos de páginas públicas (onibus.online). '
      'Horários não oficiais, que podem mudar sem aviso.';

  /// Attribution row.
  static const String aboutOsm = 'Mapa: © OpenStreetMap contributors';

  /// Licences row.
  static const String aboutLicences = 'Licenças de código aberto';

  /// Repository row.
  static const String aboutRepo = 'Código-fonte';

  // System states.

  /// Maintenance title.
  static const String maintenanceTitle = 'Serviço em manutenção';

  /// Maintenance body.
  static const String maintenanceBody = 'Os horários continuam disponíveis.';

  /// Update required title.
  static const String updateTitle = 'Atualize o app para continuar.';

  /// Update action on Android.
  static const String updateAction = 'Atualizar';

  /// Update action on web.
  static const String reloadAction = 'Recarregar';

  /// Server unavailable title.
  static const String serverDownTitle = 'Servidor indisponível no momento.';

  /// Server unavailable body.
  static const String serverDownBody = 'Tente de novo em instantes.';

  /// Not found title.
  static const String notFoundTitle = 'Página não encontrada';

  /// Generic error body.
  static const String genericError = 'Algo deu errado. Tente de novo.';

  /// Undo action used by toasts.
  static const String undo = 'Desfazer';

  // UX 2.0: answer-first surfaces.

  /// First-run welcome title on Início.
  static const String homeWelcomeTitle = 'Comece por aqui';

  /// First-run welcome body on Início.
  static const String homeWelcomeBody =
      'Escolha as linhas que você usa. Elas ficam nos favoritos.';

  /// First-run welcome primary action.
  static const String homeWelcomeChoose = 'Escolher linhas';

  /// First-run welcome dismiss action.
  static const String homeWelcomeLater = 'Agora não';

  /// Line picker sheet title.
  static const String homeChooseTitle = 'Escolha suas linhas';

  /// Line picker sheet body.
  static const String homeChooseBody =
      'Marque as linhas que você usa. Elas ficam nos favoritos e aparecem na sua próxima saída.';

  /// Line picker search field hint.
  static const String homeChooseSearchHint = 'Buscar linha ou bairro';

  /// Line picker save action.
  static const String homeChooseSave = 'Salvar linhas';

  /// Toast after saving the chosen lines.
  static const String homeChooseSaved = 'Linhas salvas.';

  /// Line picker state when the query matches nothing.
  static const String homeChooseEmpty = 'Nenhuma linha encontrada.';

  /// Eyebrow above the next-departure card.
  static const String homeNextEyebrow = 'Sua próxima saída';

  /// Next-departure state when the timetable has no more departures.
  static const String homeNextNoMore = 'Sem mais saídas hoje';

  /// First departure tomorrow, for example "Primeira amanhã: 06:10".
  static String homeNextTomorrow(String hhmm) => 'Primeira amanhã: $hhmm';

  /// Live vehicle count on the next-departure card.
  static String homeNextLineLive(int count) => count == 1
      ? '1 ônibus ao vivo nesta linha'
      : '$count ônibus ao vivo nesta linha';

  /// Certainty label when the next departure comes from the timetable.
  static const String homeNextTimetable = 'Horário da tabela';

  /// Primary action opening the line screen.
  static const String homeNextOpen = 'Acompanhar linha';

  /// Secondary action opening the timetable.
  static const String homeNextTimetableAction = 'Ver horários';

  /// Sharing card title on Início.
  static const String homeShareCardTitle = 'Compartilhar a posição do ônibus';

  /// Sharing card body on Início.
  static const String homeShareCardBody =
      'Se você está no ônibus, compartilhe a posição para quem espera.';

  /// Sharing card primary action.
  static const String homeShareCardAction = 'Compartilhar minha viagem';

  /// Sharing card secondary action opening the timetable.
  static const String homeShareCardTimetable = 'Ver horários';

  /// Compact live count value, for example "2 ao vivo".
  static String homeLiveCountValue(int count) =>
      count == 1 ? '1 ao vivo' : '$count ao vivo';

  /// Title of the next-bus block on the line screen.
  static const String lineNextTitle = 'Próximo ônibus';

  /// Label when the next bus value comes from the timetable.
  static const String lineNextScheduled = 'Próxima saída da tabela';

  /// Label when the next bus value comes from a live position.
  static const String lineNextLive = 'Ônibus ao vivo';

  /// Compact live count on the line screen, for example "1 ao vivo".
  static String lineLiveCount(int count) =>
      count == 1 ? '1 ao vivo' : '$count ao vivo';

  /// Empty live state title on the line screen.
  static const String lineNoLiveTitle = 'Nenhum ônibus ao vivo agora';

  /// Empty live state body on the line screen.
  static const String lineNoLiveBody =
      'Veja os horários ou compartilhe se estiver nesta linha.';

  /// Sharing hint under the empty live state.
  static const String lineShareHint =
      'Está nesta linha? Compartilhe para aparecer no mapa.';

  /// Walking time from the rider to the stop, for example "≈8 min a pé".
  static String lineWalkTime(int minutes) => '≈$minutes min a pé';

  /// Leave-now verdict: the rider can still walk to the stop.
  static const String lineLeaveNow = 'Saia agora';

  /// Leave-soon verdict with the recommended delay.
  static String lineLeaveSoon(int minutes) => 'Saia em ≈$minutes min';

  /// Still-time verdict: there is spare time before leaving.
  static const String lineStillTime = 'Ainda dá tempo';

  /// Verdict hint when the rider must leave immediately.
  static String lineLeaveNowHint(int etaMin, int walkMin) =>
      'O ônibus chega em $etaMin min e a caminhada leva ≈$walkMin min.';

  /// Verdict hint when the rider should leave in a few minutes.
  static String lineLeaveSoonHint(int etaMin, int leaveInMin) =>
      'O ônibus chega em $etaMin min. Saia em ≈$leaveInMin min para chegar '
      'a tempo.';

  /// Verdict hint when there is spare time.
  static String lineStillTimeHint(int etaMin, int spareMin) =>
      'O ônibus chega em $etaMin min. Você tem ≈$spareMin min de folga.';

  /// The bus is at the rider's stop.
  static const String lineAtStop = 'O ônibus está no ponto';

  /// The bus is arriving at the rider's stop.
  static const String lineArrivingNow = 'Chegando ao seu ponto';

  /// Honesty note under the walking estimate.
  static const String lineWalkEstimateNote =
      'Tempo a pé estimado pela distância em linha reta.';

  /// Opt-in prompt title for the personal walking estimate.
  static const String linePersonalPromptTitle = 'Tempo a pé até meu ponto';

  /// Opt-in prompt body for the personal walking estimate.
  static const String linePersonalPromptBody =
      'Ative a localização para ver o tempo a pé e se dá tempo de sair.';

  /// Search action on the lines screen.
  static const String linesSearchAction = 'Buscar linha';

  /// Live count summary on the lines screen.
  static String linesSummaryLive(int count) =>
      count == 1 ? '1 ao vivo' : '$count ao vivo';

  /// Live count caption on a search result row.
  static String searchResultLive(int count) =>
      count == 1 ? '1 ao vivo' : '$count ao vivo';

  // Shortcuts.

  /// Shortcut editor title when adding.
  static const String shortcutEditorTitleAdd = 'Adicionar atalho';

  /// Shortcut editor title when editing.
  static const String shortcutEditorTitleEdit = 'Editar atalho';

  /// Shortcut editor save action.
  static const String shortcutEditorSave = 'Salvar';

  /// Shortcut editor edit action.
  static const String shortcutEditorEdit = 'Editar';

  /// Shortcut editor remove action.
  static const String shortcutEditorRemove = 'Remover';

  /// Shortcut custom name hint.
  static const String shortcutEditorCustomHint = 'Nome do atalho';

  /// Shortcut line search hint.
  static const String shortcutEditorSearchHint = 'Buscar linha';

  /// Shortcut empty search result.
  static const String shortcutEditorNoLines = 'Nenhuma linha encontrada';

  /// Shortcut kind home.
  static const String shortcutKindHome = 'Casa';

  /// Shortcut kind work.
  static const String shortcutKindWork = 'Trabalho';

  /// Shortcut kind school.
  static const String shortcutKindSchool = 'Escola';

  /// Shortcut kind university.
  static const String shortcutKindUniversity = 'Faculdade';

  /// Shortcut kind custom.
  static const String shortcutKindCustom = 'Outro';

  /// Trip notification title shown while sharing.
  static String tripNotificationTitle(String line) =>
      'Compartilhando a linha $line';

  /// Trip notification body text.
  static const String tripNotificationText = 'Toque para abrir ou encerrar.';

  /// Title when only approximate location is granted.
  static const String permissionImpreciseTitle = 'Localização aproximada';

  /// Title when location services are off.
  static const String permissionServicesOffTitle = 'Localização desligada';

  /// Title when notification permission is denied.
  static const String permissionNotificationsTitle = 'Notificações desligadas';

  /// Title when the browser does not support geolocation.
  static const String permissionUnsupportedTitle = 'Navegador sem suporte';

  /// Title when a trip could not be started.
  static const String shareProgressFailedTitle =
      'Não foi possível iniciar a viagem';

  /// Stop sheet header when the stop has no posted name.
  static const String stopTitle = 'Ponto de ônibus';

  /// Honest label above fixed terminal departure times.
  static const String stopFixedLabel = 'Tabela (saída do terminal)';

  /// Fixed section when the line has no departures left today.
  static const String stopNoFixed = 'Sem mais saídas hoje';

  /// Fixed section when the line has no schedules at all.
  static const String stopNoSchedules = 'Sem horários cadastrados';

  /// Label above live predicted arrivals.
  static const String stopPredictionLabel = 'Previsão';

  /// Label above the typical passage time from aggregate history.
  static const String stopHistoryLabel = 'Histórico';

  /// Typical passage time today, for example "Costuma passar às 07:32".
  static String stopHistoryToday(String hhmm) => 'Costuma passar às $hhmm';

  /// Typical passage time tomorrow, for example
  /// "Costuma passar amanhã às 06:10".
  static String stopHistoryTomorrow(String hhmm) =>
      'Costuma passar amanhã às $hhmm';

  /// History section when this line has no aggregate history at this stop.
  static const String stopNoHistory = 'Sem histórico ainda';

  /// Wall-clock arrival today from a learned live ETA, for example
  /// "Hoje, no ritmo atual: 12:04".
  static String stopArrivesAtPace(String hhmm) => 'Hoje, no ritmo atual: $hhmm';

  /// Wall-clock arrival today from the distance fallback estimate, for
  /// example "Hoje, estimativa: 12:15".
  static String stopArrivesEstimated(String hhmm) => 'Hoje, estimativa: $hhmm';

  /// Live prediction fetch failure.
  static const String stopFetchFailed = 'Não foi possível atualizar';

  /// No live bus approaching this stop.
  static const String stopNoPrediction = 'Sem previsão ao vivo';

  /// Stop sheet when no line is known for the stop.
  static const String stopNoLines = 'Nenhuma linha conhecida neste ponto';

  /// Predicted arrival at or under 60 seconds.
  static const String stopNow = 'Agora';

  /// Fallback row name when the static line data has no entry yet.
  static String stopLineFallback(int lineId) => 'Linha $lineId';

  /// Map semantics label for a named stop.
  static String stopLabel(String name) => 'Ponto: $name';
}
