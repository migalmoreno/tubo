(ns tubo.system
  (:require
   [aero.core :as aero]
   [integrant.core :as ig]
   [clojure.java.io :refer [file resource]]
   tubo.config
   tubo.db
   tubo.extractors.newpipe
   tubo.router
   tubo.http))

(defmethod aero/reader 'ig/ref
  [_ _ value]
  (ig/ref value))

(defn config
  [profile]
  (let [src (or (some-> (System/getenv "TUBO_CONFIG") file)
                (resource "config.edn"))]
    (:tubo/system (aero/read-config src {:profile profile}))))
