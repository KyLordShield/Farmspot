import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:farmspot_app/models/conversation.dart';
import 'package:farmspot_app/screens/in_app_messages_screen.dart';
import 'package:farmspot_app/screens/messages_inbox_screen.dart';
import 'package:farmspot_app/services/message_service.dart';

Map<String, dynamic> conversationJson({
  String id = 'CNV0001',
  String otherName = 'React A',
  String? otherPhoto,
  String? cropName = 'carrot',
  int unread = 0,
  String role = 'BUYER',
  String? lastMessage = 'last one',
}) {
  return {
    'id': id,
    'listing_id': 'LST0001',
    'buyer_id': 'BUY0001',
    'seller_farmer_id': 'FMR0001',
    'farm_id': 'FRM0001',
    'last_message': lastMessage,
    'last_message_at':
        DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(),
    'created_at': DateTime.now().toIso8601String(),
    'unread_count': unread,
    'my_role': role,
    'farm': {
      'id': 'FRM0001',
      'name': 'React A Farm',
      'barangay': 'Sudlon II'
    },
    'other_party': {'id': 'USR0002', 'name': otherName, 'photo': otherPhoto},
    'listing': {
      'id': 'LST0001',
      'crop_icon': cropName,
      'image': null,
      'category': {'id': 'CAT0001', 'name': 'Vegetables'},
      'farm': {
        'id': 'FRM0001',
        'name': 'React A Farm',
        'barangay': 'Sudlon II'
      },
    },
  };
}

ChatMessage message({
  required String id,
  required String content,
  required bool isMine,
  String? imageUrl,
  double? latitude,
  double? longitude,
  String? locationLabel,
  String? farmId,
  int minutesAgo = 1,
}) {
  return ChatMessage(
    id: id,
    conversationId: 'CNV0001',
    senderId: isMine ? 'USR0001' : 'USR0002',
    content: content,
    imageUrl: imageUrl,
    latitude: latitude,
    longitude: longitude,
    locationLabel: locationLabel,
    farmId: farmId,
    isMine: isMine,
    isRead: isMine,
    createdAt: DateTime.now().subtract(Duration(minutes: minutesAgo)),
  );
}

/// A raw `GET /api/farms` row, matching what FarmService.getFarms returns.
Map<String, dynamic> farmRow({
  String id = 'FRM0001',
  String name = 'React A Farm',
  String barangay = 'Sudlon II',
  String status = 'APPROVED',
  double? latitude = 10.3157,
  double? longitude = 123.8854,
}) {
  return {
    'FRM_ID': id,
    'FRM_NAME': name,
    'FRM_BARANGAY': barangay,
    'FRM_STATUS': status,
    'FRM_LATITUDE': latitude,
    'FRM_LONGITUDE': longitude,
  };
}

/// In-memory stand-in for the backend, so the chat's polling, sending and
/// failure handling are exercised without a server.
class FakeGateway implements MessagesGateway {
  List<ChatMessage> stored = [];
  List<Conversation> inbox = [];
  String? sendError;
  int messageReads = 0;
  int sends = 0;
  String? lastAfterCursor;
  String? lastImagePath;

  /// When set, the fake holds the response until the test completes the gate,
  /// so a slow upload can be proven to show progress while it is in flight.
  Completer<void>? sendGate;

  @override
  Future<Conversation> startConversation(String listingId) async =>
      Conversation.fromJson(conversationJson());

  @override
  Future<List<Conversation>> fetchConversations() async => inbox;

  @override
  Future<List<ChatMessage>> fetchMessages(String conversationId,
      {String? after}) async {
    messageReads++;
    lastAfterCursor = after;
    if (after == null) return List.of(stored);
    // Mirror the server's incremental contract: everything newer than the
    // cursor the client already holds.
    final index = stored.indexWhere((m) => m.id == after);
    if (index < 0) return List.of(stored);
    return stored.sublist(index + 1);
  }

  @override
  Future<ChatMessage> sendMessage(String conversationId, String content,
      {XFile? image}) async {
    sends++;
    lastImagePath = image?.path;
    if (sendError != null) throw Exception(sendError!);
    if (sendGate != null) await sendGate!.future;
    final saved = message(
      id: 'MSGNEW$sends',
      content: content,
      isMine: true,
      imageUrl: image == null
          ? null
          : 'https://example.invalid/photo$sends.jpg',
    );
    stored = [...stored, saved];
    return saved;
  }

  @override
  Future<ChatMessage> sendFarmLocation(
    String conversationId,
    String farmId, {
    String? label,
  }) async {
    sends++;
    if (sendError != null) throw Exception(sendError!);
    if (sendGate != null) await sendGate!.future;
    final saved = ChatMessage(
      id: 'MSGNEW$sends',
      conversationId: conversationId,
      senderId: 'USR0001',
      content: '',
      latitude: 10.3157,
      longitude: 123.8854,
      locationLabel: label,
      farmId: farmId,
      isMine: true,
      isRead: false,
      createdAt: DateTime.now(),
    );
    stored = [...stored, saved];
    return saved;
  }
}

Conversation thread({String role = 'BUYER', String otherName = 'React A'}) =>
    Conversation.fromJson(conversationJson(role: role, otherName: otherName));

Future<void> _pumpChat(
  WidgetTester tester,
  FakeGateway api, {
  Conversation? conversation,
  Future<List<Map<String, dynamic>>> Function()? loadMyFarms,
}) async {
  SharedPreferences.setMockInitialValues({'auth_token': 'test-token'});
  await tester.pumpWidget(
    MaterialApp(
      home: InAppMessagesScreen(
        conversation: conversation ?? thread(),
        gateway: api,
        loadMyFarms: loadMyFarms,
      ),
    ),
  );
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 100));
}

void main() {
  testWidgets('shows when the other participant was last active', (tester) async {
    final json = conversationJson();
    final other = json['other_party'] as Map<String, dynamic>;
    other['status'] = 'ACTIVE';
    other['last_seen_at'] = DateTime.now()
        .toUtc()
        .subtract(const Duration(minutes: 3, seconds: 15))
        .toIso8601String();

    await _pumpChat(
      tester,
      FakeGateway(),
      conversation: Conversation.fromJson(json),
    );

    expect(find.text('Active 3 minutes ago'), findsOneWidget);
  });

  test('Conversation parses the server payload, including unread and role', () {
    final c = Conversation.fromJson(conversationJson(unread: 3));

    expect(c.id, 'CNV0001');
    expect(c.listingId, 'LST0001');
    expect(c.farmId, 'FRM0001');
    expect(c.farmName, 'React A Farm');
    expect(c.barangay, 'Sudlon II');
    expect(c.cropName, 'carrot',
        reason: 'the seller-typed crop name wins over the category');
    expect(c.unreadCount, 3);
    expect(c.myRole, 'BUYER');
    expect(c.isSellerSide, isFalse);
  });

  test('crop name falls back to the category when the seller typed none', () {
    final c = Conversation.fromJson(conversationJson(cropName: null));

    expect(c.cropName, 'Vegetables');
  });

  test('a missing counterparty name falls back to the role', () {
    final c = Conversation.fromJson(
        conversationJson(otherName: '', role: 'SELLER'));

    expect(c.isSellerSide, isTrue);
  });

  test('a legacy farm pin resolves through the conversation farm id', () {
    final conversation = thread();

    final legacy = message(
      id: 'MSG0001',
      content: '',
      isMine: true,
      latitude: 10.3000,
      longitude: 123.9000,
      locationLabel: 'react a farm',
    );
    expect(
      InAppMessagesScreen.sharedFarmIdFor(legacy, conversation),
      'FRM0001',
      reason: 'an old pin labelled with the farm name is still that farm',
    );

    final customLabel = message(
      id: 'MSG0002',
      content: '',
      isMine: true,
      latitude: 10.3000,
      longitude: 123.9000,
      locationLabel: 'Farm gate',
    );
    expect(
      InAppMessagesScreen.sharedFarmIdFor(customLabel, conversation),
      '',
      reason: 'a custom meeting-point label must stay a coordinate-only pin',
    );

    final modern = message(
      id: 'MSG0003',
      content: '',
      isMine: true,
      latitude: 10.3000,
      longitude: 123.9000,
      locationLabel: 'Other Farm',
      farmId: 'FRM0002',
    );
    expect(
      InAppMessagesScreen.sharedFarmIdFor(modern, conversation),
      'FRM0002',
      reason: 'a stored farm id always wins',
    );
  });

  testWidgets('chat renders the real history from the backend', (tester) async {
    final api = FakeGateway()
      ..stored = [
        message(id: 'MSG0001', content: 'Is the carrot available?', isMine: false),
        message(id: 'MSG0002', content: 'Yes, plenty!', isMine: true),
      ];

    await _pumpChat(tester, api);

    expect(find.text('Is the carrot available?'), findsOneWidget);
    expect(find.text('Yes, plenty!'), findsOneWidget);
    expect(find.text('React A'), findsOneWidget);
    expect(find.text('About: carrot'), findsOneWidget);
  });

  testWidgets('an empty thread prompts the buyer to start the conversation',
      (tester) async {
    await _pumpChat(tester, FakeGateway());

    expect(find.textContaining('Send the seller a question'), findsOneWidget);
  });

  testWidgets('the seller sees buyer-specific empty-state copy', (tester) async {
    await _pumpChat(tester, FakeGateway(), conversation: thread(role: 'SELLER'));

    expect(find.textContaining('Ask the buyer about the crop'), findsOneWidget);
  });

  testWidgets('header avatar shows the initial when there is no photo',
      (tester) async {
    await _pumpChat(tester, FakeGateway());

    expect(find.byType(ClipOval), findsNothing,
        reason: 'without a photo there is nothing to render as an image');
    expect(find.byType(CircleAvatar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CircleAvatar),
        matching: find.text('R'),
      ),
      findsOneWidget,
      reason: 'the fallback is the counterparty initial',
    );
    // The redundant "In-app conversation" subtitle is gone; the farm name
    // still sits under the counterparty's name.
    expect(find.text('In-app conversation'), findsNothing);
    expect(find.text('React A Farm'), findsOneWidget);
  });

  testWidgets('header avatar renders the profile photo when one exists',
      (tester) async {
    final api = FakeGateway();
    final withPhoto = Conversation.fromJson(
      conversationJson(otherPhoto: 'https://example.invalid/me.png'),
    );

    await _pumpChat(tester, api, conversation: withPhoto);

    expect(find.byType(ClipOval), findsOneWidget,
        reason: 'the photo avatar is clipped into a circle');
    // Offline test env: the URL fails, so CircleAvatar sits on the fallback.
    expect(find.byType(CircleAvatar), findsOneWidget);
    expect(
      find.descendant(
        of: find.byType(CircleAvatar),
        matching: find.text('R'),
      ),
      findsOneWidget,
      reason: 'a photo that fails to load falls back to the initial, '
          'never an empty circle',
    );
  });

  testWidgets('sending posts to the backend and renders the stored row',
      (tester) async {
    final api = FakeGateway();
    await _pumpChat(tester, api);

    await tester.enterText(find.byType(TextField), 'Can I pick up tomorrow?');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.sends, 1, reason: 'a message must reach the backend');
    expect(find.text('Can I pick up tomorrow?'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      '',
      reason: 'the input clears once the server has stored the message',
    );
  });

  testWidgets('a failed send is surfaced and the text is not lost',
      (tester) async {
    final api = FakeGateway()..sendError = 'Server hiccup';
    await _pumpChat(tester, api);

    await tester.enterText(find.byType(TextField), 'hello?');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Server hiccup'), findsOneWidget);
    expect(
      tester.widget<TextField>(find.byType(TextField)).controller?.text,
      'hello?',
      reason: 'the buyer must be able to retry without retyping',
    );
  });

  testWidgets('an empty message is never sent', (tester) async {
    final api = FakeGateway();
    await _pumpChat(tester, api);

    await tester.enterText(find.byType(TextField), '    ');
    await tester.tap(find.byIcon(Icons.send_rounded));
    await tester.pump();

    expect(api.sends, 0, reason: 'whitespace is not a message');
  });

  test('an image-only message parses its photo url and reports hasImage', () {
    final photo = ChatMessage.fromJson({
      'id': 'MSG0009',
      'conversation_id': 'CNV0001',
      'sender_id': 'USR0002',
      'is_mine': false,
      'content': '',
      'image_url': 'https://example.invalid/carrot.jpg',
      'is_read': false,
      'created_at': DateTime.now().toIso8601String(),
    });

    expect(photo.hasImage, isTrue);
    expect(photo.content, isEmpty,
        reason: 'the caption may be empty on a photo message');
    final text = ChatMessage.fromJson({
      'id': 'MSG0010',
      'conversation_id': 'CNV0001',
      'sender_id': 'USR0002',
      'is_mine': false,
      'content': 'hello',
      'image_url': null,
      'is_read': false,
      'created_at': DateTime.now().toIso8601String(),
    });
    expect(text.hasImage, isFalse);
  });

  testWidgets('a photo message renders as an image bubble with its caption',
      (tester) async {
    final api = FakeGateway()
      ..stored = [
        message(
          id: 'MSG0011',
          content: 'Harvested this morning',
          isMine: false,
          imageUrl: 'https://example.invalid/harvest.jpg',
          minutesAgo: 2,
        ),
        message(id: 'MSG0012', content: 'Looks great!', isMine: true),
      ];

    await _pumpChat(tester, api);

    expect(find.text('Harvested this morning'), findsOneWidget);
    expect(find.text('Looks great!'), findsOneWidget);
    // The image is wrapped for tap-to-zoom inside the bubble. The offline test
    // env fails the fetch, but the bubble still exists around the URL.
    expect(find.byType(Image), findsWidgets,
        reason: 'the photo bubble must try to render the network image');
    expect(find.byType(InAppMessagesScreen), findsOneWidget);
  });

  testWidgets('sending a photo posts it to the backend and renders a photo bubble',
      (tester) async {
    final api = FakeGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: InAppMessagesScreen(
          conversation: thread(),
          gateway: api,
          pickImage: (_) async => XFile('C:/tmp/harvest.jpg'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(InAppMessagesScreen.attachPhotoKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.sends, 1, reason: 'a picked photo must reach the backend');
    expect(api.lastImagePath, 'C:/tmp/harvest.jpg',
        reason: 'the picked file must be the one uploaded');
  });

  testWidgets('a cancelled photo pick sends nothing', (tester) async {
    final api = FakeGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: InAppMessagesScreen(
          conversation: thread(),
          gateway: api,
          pickImage: (_) async => null,
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(InAppMessagesScreen.attachPhotoKey));
    await tester.pump();

    expect(api.sends, 0,
        reason: 'closing the gallery without a photo is not a message');
  });

  testWidgets('a quick double tap on the photo button sends exactly one image',
    (tester) async {
    final api = FakeGateway();
    final picks = <ImageSource>[];
    // The gallery stays open (pending) while both taps land on the button.
    final pickGate = Completer<XFile?>();
    await tester.pumpWidget(
      MaterialApp(
        home: InAppMessagesScreen(
          conversation: thread(),
          gateway: api,
          pickImage: (source) async {
            picks.add(source);
            return pickGate.future;
          },
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(InAppMessagesScreen.attachPhotoKey));
    await tester.tap(find.byKey(InAppMessagesScreen.attachPhotoKey));
    await tester.pump();

    expect(picks.length, 1,
        reason: 'the composer must lock before the picker opens, so the '
            'second tap is ignored');

    pickGate.complete(XFile('C:/tmp/harvest.jpg'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.sends, 1,
        reason: 'one photo pick must produce exactly one send');
  });

  testWidgets('a failing picker explains itself instead of doing nothing',
      (tester) async {
    final api = FakeGateway();
    await tester.pumpWidget(
      MaterialApp(
        home: InAppMessagesScreen(
          conversation: thread(),
          gateway: api,
          pickImage: (_) async => throw StateError('picker crashed'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(InAppMessagesScreen.attachPhotoKey));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Could not open your photo gallery.'), findsOneWidget,
        reason: 'a picker crash must surface instead of eating the tap');
    expect(api.sends, 0);
  });

  testWidgets('a photo upload shows progress while in flight, then clears',
      (tester) async {
    final api = FakeGateway()..sendGate = Completer<void>();
    await tester.pumpWidget(
      MaterialApp(
        home: InAppMessagesScreen(
          conversation: thread(),
          gateway: api,
          pickImage: (_) async => XFile('C:/tmp/harvest.jpg'),
        ),
      ),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    await tester.tap(find.byKey(InAppMessagesScreen.attachPhotoKey));
    await tester.pump();

    expect(api.sends, 1, reason: 'the upload must have started');
    expect(find.byType(LinearProgressIndicator), findsOneWidget,
        reason: 'an in-flight photo upload needs a visible progress bar, '
            'not a frozen composer');
    expect(find.byType(CircularProgressIndicator), findsOneWidget,
        reason: 'the send button spins while the photo is uploading');

    // The slow upload finishes; the bar and spinner should both go away.
    api.sendGate!.complete();
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(LinearProgressIndicator), findsNothing);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('a seller shares one of their farms and the buyer can navigate',
      (tester) async {
    final api = FakeGateway();
    await _pumpChat(
      tester,
      api,
      conversation: thread(role: 'SELLER'),
      loadMyFarms: () async => [farmRow()],
    );

    expect(find.byKey(InAppMessagesScreen.attachLocationKey), findsOneWidget);

    await tester.tap(find.byKey(InAppMessagesScreen.attachLocationKey));
    await tester.pumpAndSettle();

    expect(find.text('Share farm location'), findsOneWidget);
    expect(find.byKey(InAppMessagesScreen.shareFarmKey('FRM0001')),
        findsOneWidget);

    await tester.tap(find.text('Send location'));
    await tester.pumpAndSettle();

    expect(api.stored.last.farmId, 'FRM0001');
    expect(api.stored.last.locationLabel, 'React A Farm');
    expect(api.stored.last.latitude, closeTo(10.3157, 0.0000001));
    // The header already names the farm, so the card is the second occurrence.
    expect(find.text('React A Farm'), findsWidgets);
    expect(find.text('Tap to open directions'), findsOneWidget);
  });

  testWidgets('a seller with several farms chooses which one to share',
      (tester) async {
    final api = FakeGateway();
    await _pumpChat(
      tester,
      api,
      conversation: thread(role: 'SELLER'),
      loadMyFarms: () async => [
        farmRow(),
        farmRow(
          id: 'FRM0002',
          name: 'Uphill Farm',
          barangay: 'Busay',
        ),
      ],
    );

    await tester.tap(find.byKey(InAppMessagesScreen.attachLocationKey));
    await tester.pumpAndSettle();

    expect(find.text('React A Farm'), findsWidgets);
    expect(find.text('Uphill Farm'), findsOneWidget);

    await tester.tap(find.byKey(InAppMessagesScreen.shareFarmKey('FRM0002')));
    await tester.pump();
    await tester.tap(find.text('Send location'));
    await tester.pumpAndSettle();

    expect(api.stored.last.farmId, 'FRM0002');
    expect(api.stored.last.locationLabel, 'Uphill Farm');
  });

  testWidgets('the buyer side has no share-location button', (tester) async {
    await _pumpChat(tester, FakeGateway());

    expect(find.byKey(InAppMessagesScreen.attachLocationKey), findsNothing);
  });

  testWidgets('a shared farm from the other side renders as a tappable card',
      (tester) async {
    final api = FakeGateway()
      ..stored = [
        message(
          id: 'MSG0001',
          content: '',
          isMine: false,
          latitude: 10.3157,
          longitude: 123.8854,
          locationLabel: 'React A Farm',
          farmId: 'FRM0001',
        ),
      ];
    await _pumpChat(tester, api);

    expect(find.text('React A Farm'), findsWidgets);
    expect(find.text('Tap to open directions'), findsOneWidget);
    expect(find.byIcon(Icons.navigation_outlined), findsOneWidget);
    expect(find.byIcon(Icons.agriculture_outlined), findsOneWidget);
  });

  testWidgets('a farm without a map pin cannot be shared', (tester) async {
    final api = FakeGateway();
    await _pumpChat(
      tester,
      api,
      conversation: thread(role: 'SELLER'),
      loadMyFarms: () async => [
        farmRow(latitude: null, longitude: null),
      ],
    );

    await tester.tap(find.byKey(InAppMessagesScreen.attachLocationKey));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('None of your farms has a map location'),
      findsOneWidget,
    );
    final button = tester.widget<ElevatedButton>(
      find.widgetWithText(ElevatedButton, 'Send location'),
    );
    expect(button.onPressed, isNull);
    expect(api.stored, isEmpty);
    expect(api.sends, 0);
  });

  testWidgets('an open thread polls and shows a new reply without a refresh',
      (tester) async {
    final api = FakeGateway()
      ..stored = [message(id: 'MSG0001', content: 'Freshly harvested', isMine: false)];
    await _pumpChat(tester, api);

    expect(api.messageReads, 1, reason: 'history is read once on open');
    expect(api.lastAfterCursor, isNull,
        reason: 'the first read asks for the whole thread');

    // The other side replies while this thread sits open.
    api.stored = [
      ...api.stored,
      message(id: 'MSG0002', content: 'On my way now', isMine: false, minutesAgo: 0),
    ];

    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 100));

    expect(api.messageReads, greaterThan(1),
        reason: 'an open chat must re-read the thread on a timer');
    expect(api.lastAfterCursor, 'MSG0001',
        reason: 'polls must only ask for what is newer than what we hold');
    expect(find.text('On my way now'), findsOneWidget,
        reason: 'a reply appears without the user pulling to refresh');
  });

  testWidgets('a poll echo of a held row cannot render a duplicate bubble',
      (tester) async {
    final api = FakeGateway()
      ..stored = [message(id: 'MSG0001', content: 'Freshly harvested', isMine: false)];
    await _pumpChat(tester, api);
    expect(find.text('Freshly harvested'), findsOneWidget);

    // The server transiently hands back the same row again (the classic
    // echo of a just-sent message racing the poll).
    api.stored = [...api.stored, api.stored.last];

    await tester.pump(const Duration(seconds: 4));
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Freshly harvested'), findsOneWidget,
        reason: 'one message id must render exactly one bubble');
  });

  testWidgets('polling stops once the screen is closed', (tester) async {
    final api = FakeGateway();
    await _pumpChat(tester, api);

    final readsWhileOpen = api.messageReads;
    await tester.pumpWidget(const MaterialApp(home: Scaffold()));
    await tester.pump(const Duration(seconds: 12));

    expect(api.messageReads, readsWhileOpen,
        reason: 'a closed chat must not keep hitting the server');
  });

  testWidgets('inbox lists threads with unread counts and opens one',
      (tester) async {
    SharedPreferences.setMockInitialValues({'auth_token': 'test-token'});
    final api = FakeGateway()
      ..inbox = [
        Conversation.fromJson(conversationJson(unread: 2)),
        Conversation.fromJson(conversationJson(
            id: 'CNV0002', otherName: 'Maria Santos', cropName: 'lettuce')),
      ];

    await tester.pumpWidget(
      MaterialApp(home: MessagesInboxScreen(gateway: api)),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('React A'), findsOneWidget);
    expect(find.text('Maria Santos'), findsOneWidget);
    expect(find.text('2'), findsOneWidget, reason: 'unread badge is shown');
    expect(find.text('About carrot'), findsOneWidget);
    expect(find.text('About lettuce'), findsOneWidget);

    await tester.tap(find.text('React A'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.byType(InAppMessagesScreen), findsOneWidget);
  });

  testWidgets('an empty inbox explains what to do next', (tester) async {
    SharedPreferences.setMockInitialValues({'auth_token': 'test-token'});
    await tester.pumpWidget(
      MaterialApp(home: MessagesInboxScreen(gateway: FakeGateway())),
    );
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('No messages yet'), findsOneWidget);
  });
}
