import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/error_mapper.dart';
import 'counters_providers.dart';

class CounterFormScreen extends ConsumerStatefulWidget {
  final String establishmentId;
  final Map<String, dynamic>? existingCounter;

  const CounterFormScreen({
    super.key,
    required this.establishmentId,
    this.existingCounter,
  });

  bool get isEdit => existingCounter != null;

  @override
  ConsumerState<CounterFormScreen> createState() => _CounterFormScreenState();
}

class _CounterFormScreenState extends ConsumerState<CounterFormScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _nameCtrl = TextEditingController(
      text: widget.existingCounter?['name'] as String? ?? '',
    );
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;

    setState(() {
      _loading = true;
      _error = null;
    });

    try {
      final repo = ref.read(countersRepositoryProvider);
      if (widget.isEdit) {
        await repo.update(
          counterId: widget.existingCounter!['id'] as String,
          name: _nameCtrl.text.trim(),
        );
      } else {
        await repo.create(
          establishmentId: widget.establishmentId,
          name: _nameCtrl.text.trim(),
        );
      }

      if (mounted) {
        ref.invalidate(countersByEstablishmentProvider(widget.establishmentId));
        Navigator.pop(context, true);
      }
    } catch (e) {
      setState(() {
        _loading = false;
        _error = mapErrorToMessage(e);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isEdit ? 'Modifier le guichet' : 'Nouveau guichet'),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(16),
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: _nameCtrl,
                  decoration: const InputDecoration(
                    labelText: 'Nom du guichet *',
                    hintText: 'Guichet 1, Guichet A...',
                    border: OutlineInputBorder(),
                  ),
                  validator: (v) {
                    if (v == null || v.trim().isEmpty) {
                      return 'Le nom est obligatoire';
                    }
                    return null;
                  },
                ),
                const SizedBox(height: 24),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: Text(
                      _error!,
                      style: const TextStyle(color: Colors.red),
                    ),
                  ),
                FilledButton(
                  onPressed: _loading ? null : _submit,
                  child: _loading
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(widget.isEdit ? 'Enregistrer' : 'Créer'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
