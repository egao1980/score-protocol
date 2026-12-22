;;;; 0.5.0: measurements of recognised elements in provenance
;;;; (score-protocol#13). Rules: the Measurements section of src/elements.lisp,
;;;; the :MEASUREMENTS grammar row of src/sexp.lisp, and the provenance
;;;; paragraphs of src/edits.lisp. Expected values were worked out from those
;;;; headers and checked against a separate reference implementation.

(in-package #:score-protocol/tests)

(defparameter +measured-base+
  '(:score
    :id-counter 0
    :measures ((:measure :id "m1" :time "4/4" :key "C major"))
    :parts ((:part :id "p1" :staves ((:staff :id "s1"))
             :voices ((:voice :id "v1"
                       :measures (((:note :id "a" :pitch "C4" :duration 1/2
                                    :provenance (:source :transcription
                                                 :backend "score-backend-midi"
                                                 :time-range (0 1/2)
                                                 :measurements (:cents -12 :onset-error 1/40)))
                                   (:note :id "b" :pitch "D4" :duration 1/2))))))))
  "A score whose note a carries measurements, in canonical key order.")

(defvar *measured-base* nil)
(defun measured-base ()
  (or *measured-base* (setf *measured-base* (sexp-to-score +measured-base+))))

;;; Construction and accessors ------------------------------------------------------

(deftest measurements-construction
  (let* ((input (list :onset-error 1/40 :cents -12))
         (prov (make-provenance :source :transcription :backend "b"
                                :page 1 :bbox '(0 0 1 1) :time-range '(0 1)
                                :measurements input)))
    (ok (provenance-p prov))
    (ok (equal '(:cents -12 :onset-error 1/40) (provenance-measurements prov))
        "stored sorted by keyword name")
    (ok (not (eq input (provenance-measurements prov))) "a fresh list")
    (setf (car input) :cents)
    (ok (equal '(:cents -12 :onset-error 1/40) (provenance-measurements prov))
        "changing the input list does not change the provenance")
    (ok (null (provenance-measurements (make-provenance :source :user))) "NIL by default")
    (let ((p (make-provenance :source :midi :measurements '(:cents 3 :level 1/2 :weight 2.5))))
      (ok (equal '(:cents 3 :level 1/2 :weight 2.5) (provenance-measurements p))
          "integers, ratios and floats are reals"))))

(deftest-parametrize measurements-type-errors
    ((label measurements)
     ("not a list" :cents)
     ("odd length" '(:cents))
     ("dotted" '(:cents . 1))
     ("a string key" '("cents" 1))
     ("a non-real value" '(:cents "flat"))
     ("a complex value" '(:cents #C(1 2)))
     ("a key twice" '(:cents 1 :cents 2)))
  (ok (signals (make-provenance :source :omr :measurements measurements) 'type-error) label))

(deftest measurements-in-provenance-copy-and-views
  (let* ((score (measured-base))
         (prov (element-provenance (find-element score "a")))
         (copy (copy-score score)))
    (ok (eq prov (element-provenance (find-element copy "a"))))
    (ok (equal '(:cents -12 :onset-error 1/40)
               (provenance-measurements (element-provenance (find-element copy "a")))))
    (ok (eq prov (element-provenance (find-element (extract-part score "p1") "a"))))))

;;; The canonical form and equality ------------------------------------------------

(deftest measurements-canonical-form
  (let ((score (measured-base)))
    (ok (equal '(:note :id "a" :pitch "C4" :duration 1/2
                 :provenance (:source :transcription :backend "score-backend-midi"
                              :time-range (0 1/2)
                              :measurements (:cents -12 :onset-error 1/40)))
               (form-of score "a")))
    (ok (equal +measured-base+ (score-to-sexp score)))
    (ok (score-equal score (sexp-to-score (score-to-sexp score))))
    (ok (equal +measured-base+ (score-to-sexp (sexp-to-score +measured-base+))))
    ;; Reading sorts the measurement keys into canonical order.
    (let* ((form (subst '(:onset-error 1/40 :cents -12) '(:cents -12 :onset-error 1/40)
                        +measured-base+ :test #'equal))
           (read (sexp-to-score form)))
      (ok (equal '(:cents -12 :onset-error 1/40)
                 (provenance-measurements (element-provenance (find-element read "a")))))
      (ok (equal +measured-base+ (score-to-sexp read)))
      (ok (score-equal score read)))))

(deftest measurements-and-origin-canonical-order
  (let ((form '(:chord-symbol :id "x1" :bar 1 :offset 0
                :symbol (:root "C" :quality :major)
                :provenance (:source :engine
                             :origin (:id "h1")
                             :measurements (:cents 5)))))
    (ok (equal form (element-to-sexp (sexp-to-element form)))))
  (ok (signals (sexp-to-element
                '(:chord-symbol :id "x1" :bar 1 :offset 0
                  :symbol (:root "C" :quality :major)
                  :provenance (:source :engine
                               :measurements (:cents))))
               'type-error)
      "an odd measurement plist read from sexp is the constructor's TYPE-ERROR"))

(deftest-parametrize score-equal-compares-measurements
    ((label new-measurements)
     ("another value" '(:cents -13 :onset-error 1/40))
     ("an extra key" '(:cents -12 :onset-error 1/40 :level 1))
     ("no measurements" nil))
  (let* ((changed (subst new-measurements '(:cents -12 :onset-error 1/40)
                         +measured-base+ :test #'equal))
         (new (sexp-to-score changed)))
    (ok (not (score-equal (measured-base) new)) label)))

;;; Edits that keep provenance keep measurements -----------------------------------

(deftest edits-that-keep-provenance-keep-measurements
  (let* ((score (measured-base))
         (op (make-set-pitch :id "b" :pitch (parse-pitch "E4")))
         (edited (apply-edit score op))
         (a (find-element edited "a"))
         (b (find-element edited "b")))
    (ok (eq (find-element score "a") a) "the note left alone is shared")
    (ok (eq (element-provenance (find-element score "a")) (element-provenance a)))
    (ok (equal '(:cents -12 :onset-error 1/40) (provenance-measurements (element-provenance a))))
    (ok (equal '(:source :user) (getf (cdr (form-of edited "b")) :provenance))
        "the changed note's new :user provenance has no measurements")
    (ok (null (provenance-measurements (element-provenance b))))
    (ok (score-equal score (apply-edit edited (invert-edit score op)))
        "the inverse restores the measurements")))

(deftest given-elements-are-stored-with-measurements
  (let* ((score (measured-base))
         (spanner (make-spanner :id "sp1" :kind :slur :start "a" :end "b"
                                :provenance (make-provenance :source :omr
                                                             :measurements '(:cents 7))))
         (new (apply-edit score (make-add-spanner :spanner spanner))))
    (ok (eq spanner (find-element new "sp1")))
    (ok (equal '(:cents 7)
               (provenance-measurements (element-provenance (find-element new "sp1")))))))
