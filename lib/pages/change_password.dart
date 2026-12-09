import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:andsafe/l10n/app_localizations.dart';
import 'package:andsafe/models/note.dart';
import 'package:andsafe/models/signature.dart';
import 'package:andsafe/utils/andsafe_crypto.dart';
import 'package:andsafe/utils/logger.dart';
import 'package:andsafe/utils/notification.dart';
import 'package:andsafe/utils/services/biometric_service.dart';
import 'package:andsafe/utils/services/note_service.dart';
import 'package:andsafe/utils/services/signature_service.dart';
import 'package:material_ui/material_ui.dart';
import 'package:loading_overlay/loading_overlay.dart';
import 'package:provider/provider.dart';
import 'package:sqflite/sqflite.dart';

class ChangePasswordPage extends StatefulWidget {
  const ChangePasswordPage({super.key});

  @override
  State<StatefulWidget> createState() {
    return _ChangePasswordPageState();
  }
}

class _ChangePasswordPageState extends State<ChangePasswordPage> {
  final _formKey = GlobalKey<FormState>();
  final _origPasswordController = TextEditingController();
  final _newPassword1Controller = TextEditingController();
  final _newPassword2Controller = TextEditingController();
  bool _isBusy = false;
  bool _obscureOrigPassword = true;
  bool _obscureNewPassword1 = true;
  bool _obscureNewPassword2 = true;

  final StreamController<int> _progressStreamController = StreamController<int>();
  late final Stream<int> _progressStream =
      _progressStreamController.stream.asBroadcastStream();

  int _totalToReEncrypt = 0;
  int _currentlyReEncrypting = 0;

  @override
  void dispose() {
    _origPasswordController.text = '';
    _newPassword1Controller.text = '';
    _newPassword2Controller.text = '';
    _origPasswordController.dispose();
    _newPassword1Controller.dispose();
    _newPassword2Controller.dispose();
    _progressStreamController.close();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
        appBar: AppBar(
          title: Text(AppLocalizations.of(context)!.changePasswordTitle),
        ),
        body: LoadingOverlay(
            isLoading: _isBusy,
            progressIndicator: _buildProgressIndicator(),
            child: Container(
              padding: EdgeInsets.symmetric(horizontal: 20),
              child: Form(
                key: _formKey,
                child: SingleChildScrollView(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _buildVerticalSpacing(),
                      _buildOrigPasswordField(),
                      _buildVerticalSpacing(),
                      _buildNewPassword1Field(),
                      _buildVerticalSpacing(),
                      _buildNewPassword2Field(),
                      _buildVerticalSpacing(),
                      _buildActionButtons(),
                    ],
                  ),
                ),
              ),
            )));
  }

  Widget _buildVerticalSpacing() {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 16.0),
    );
  }

  Widget _buildOrigPasswordField() {
    return TextFormField(
      autofocus: false,
      controller: _origPasswordController,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
          contentPadding:
              EdgeInsets.only(left: 15, bottom: 11, top: 11, right: 15),
          labelText: AppLocalizations.of(context)!.currentPassword,
          suffixIcon: IconButton(
            icon: Icon(
                _obscureOrigPassword ? Icons.visibility : Icons.visibility_off),
            onPressed: () {
              setState(() {
                _obscureOrigPassword = !_obscureOrigPassword;
              });
            },
          )),
      // The validator receives the text that the user has entered.
      validator: (value) {
        if (value == null || value.isEmpty) {
          return AppLocalizations.of(context)!.currentPasswordCannotBeEmpty;
        }
        return null;
      },
      obscureText: _obscureOrigPassword,
      enableSuggestions: false,
      autocorrect: false,
    );
  }

  Widget _buildNewPassword1Field() {
    return TextFormField(
      autofocus: false,
      controller: _newPassword1Controller,
      textInputAction: TextInputAction.next,
      decoration: InputDecoration(
          contentPadding:
              EdgeInsets.only(left: 15, bottom: 11, top: 11, right: 15),
          labelText: AppLocalizations.of(context)!.newPassword,
          suffixIcon: IconButton(
            icon: Icon(
                _obscureNewPassword1 ? Icons.visibility : Icons.visibility_off),
            onPressed: () {
              setState(() {
                _obscureNewPassword1 = !_obscureNewPassword1;
              });
            },
          )),
      // The validator receives the text that the user has entered.
      validator: (value) {
        if (value == null || value.isEmpty) {
          return AppLocalizations.of(context)!.newPasswordCannotBeEmpty;
        }
        return null;
      },
      obscureText: _obscureNewPassword1,
      enableSuggestions: false,
      autocorrect: false,
    );
  }

  Widget _buildNewPassword2Field() {
    return TextFormField(
      autofocus: false,
      controller: _newPassword2Controller,
      textInputAction: TextInputAction.done,
      onFieldSubmitted: (_) => _submitForm(),
      decoration: InputDecoration(
          contentPadding:
              EdgeInsets.only(left: 15, bottom: 11, top: 11, right: 15),
          labelText: AppLocalizations.of(context)!.newPassword2,
          suffixIcon: IconButton(
            icon: Icon(
                _obscureNewPassword2 ? Icons.visibility : Icons.visibility_off),
            onPressed: () {
              setState(() {
                _obscureNewPassword2 = !_obscureNewPassword2;
              });
            },
          )),
      // The validator receives the text that the user has entered.
      validator: (value) {
        if (value == null ||
            value.isEmpty ||
            value != _newPassword1Controller.text) {
          return AppLocalizations.of(context)!.newPasswordsDoNotMatch;
        }
        return null;
      },
      obscureText: _obscureNewPassword2,
      enableSuggestions: false,
      autocorrect: false,
    );
  }

  Future<void> _submitForm() async {
    // validate form fields
    if (_formKey.currentState!.validate()) {
      setState(() {
        _isBusy = true;
      });
      Uint8List? currentPassword;
      Uint8List? newPassword;
      try {
        currentPassword =
            Uint8List.fromList(utf8.encode(_origPasswordController.text));
        newPassword =
            Uint8List.fromList(utf8.encode(_newPassword1Controller.text));
        _origPasswordController.text = '';
        _newPassword1Controller.text = '';
        _newPassword2Controller.text = '';

        final noteService = Provider.of<NoteService>(context, listen: false);
        final signatureService = Provider.of<SignatureService>(context, listen: false);
        Signature? signature = await signatureService.getSignature();
        if (!mounted) return;
        final signatureCheck =
            await verifySignature(signature, currentPassword);
        if (!mounted) return;
        if (signatureCheck) {
          List<Note> allNotes = await noteService.getNotes();
          if (!mounted) return;
          _totalToReEncrypt = allNotes.length;
          _currentlyReEncrypting = 0;

          Signature newSignature = await createSignature(newPassword);
          if (!mounted) return;

          // get database transaction to update everything
          Database database = noteService.db;
          await database.transaction((txn) async {
            await signatureService.generateSignature(newSignature, txn);
            for (var note in allNotes) {
              _progressStreamController.add(++_currentlyReEncrypting);
              Uint8List plainBytes = await getNotePlainBytes(
                  note, currentPassword!,
                  version: signature!.ver);
              Note newNote = await createNote(
                  note.id,
                  note.categoryId,
                  note.title,
                  plainBytes,
                  newPassword!,
                  version: currentSignatureVer,
                  lastUpdated: note.lastUpdate);
              plainBytes.fillRange(0, plainBytes.length, 0);
              await noteService.updateNote(newNote, txn);
            }
          });

          // Clear biometric data so user is prompted to re-enroll
          // with the new password on next login
          await BiometricService().clearStoredPassword();
          if (!mounted) return;

          Navigator.pop(context, true);
        } else {
          // current password verification failed
          displaySnackBarMsg(
              context: context,
              msg: AppLocalizations.of(context)!.failedToChangePassword);
        }
      } catch (e) {
        log.fine("Failed to change password");
        log.fine(e.toString());
        if (!mounted) return;
        displaySnackBarMsg(
            context: context,
            msg: AppLocalizations.of(context)!.failedToChangePassword);
      } finally {
        currentPassword?.fillRange(0, currentPassword.length, 0);
        newPassword?.fillRange(0, newPassword.length, 0);
        if (mounted) {
          setState(() {
            _isBusy = false;
          });
        }
      }
    }
  }

  Widget _buildActionButtons() {
    return Container(
      margin: const EdgeInsets.all(10.0),
      child: ElevatedButton(
        onPressed: _submitForm,
        child: Text(AppLocalizations.of(context)!.changePasswordButton),
      ),
    );
  }

  Widget _buildProgressIndicator() {
    return StreamBuilder(
        stream: _progressStream,
        initialData: 0,
        builder: (BuildContext context, AsyncSnapshot<int> snapshot) {
          List<Widget> children;
          if (snapshot.hasError) {
            children = <Widget>[
              CircularProgressIndicator(),
            ];
          } else if (snapshot.connectionState == ConnectionState.waiting) {
            children = <Widget>[
              CircularProgressIndicator(),
              SizedBox(height: 10),
              Text(AppLocalizations.of(context)!.verifying),
            ];
          } else if (snapshot.connectionState == ConnectionState.active &&
              _totalToReEncrypt > 0) {
            children = <Widget>[
              CircularProgressIndicator(),
              SizedBox(height: 10),
              Text('${AppLocalizations.of(context)!.reEncrypting} (${snapshot.data} / $_totalToReEncrypt)'),
            ];
          } else {
            children = <Widget>[
              CircularProgressIndicator(),
            ];
          }
          return Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.center,
            children: children,
          );
        });
  }
}
